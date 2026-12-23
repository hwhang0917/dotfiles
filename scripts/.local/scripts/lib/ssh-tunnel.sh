# shellcheck shell=bash
# Shared lifecycle (open / close / status) for single-port SSH tunnels.
# Sourced by `socks` and `hproxy`; not executable on its own.
#
# The sourcing script must define:
#   TUNNEL_NAME            command name, used in messages and the control socket
#   TUNNEL_LABEL           human description, e.g. "SOCKS5 proxy"
#   DEFAULT_HOST           SSH host alias used when none is given
#   DEFAULT_PORT           local port used when none is given
#   print_usage            usage text on stdout
#   forward_flags          <port> [extra open args...] -> ssh forward flags, one per line
#   print_connection_hints <port> -> how to use the tunnel once it is up
# and may define:
#   check_end_to_end       <port> -> extra health check run by `status`

SSH_KEEPALIVE_INTERVAL_SECONDS=30
SSH_KEEPALIVE_MAX_MISSES=3
POLL_INTERVAL_SECONDS=0.25
LISTEN_POLL_TRIES=12   # ~3s for ssh to start listening
EXIT_POLL_TRIES=8      # ~2s for ssh to exit after SIGTERM

RED=$'\e[31m'
GREEN=$'\e[32m'
YELLOW=$'\e[33m'
BLUE=$'\e[34m'
BOLD=$'\e[1m'
RESET=$'\e[0m'

info() { echo "${BLUE}→${RESET} $*"; }
ok()   { echo "${GREEN}✓${RESET} $*"; }
warn() { echo "${YELLOW}!${RESET} $*"; }
fail() { echo "${RED}✗${RESET} $*" >&2; }
die()  { fail "$@"; exit 1; }

usage() {
    print_usage >&2
    exit 1
}

# Dedicated control socket per local port so 'close' tears down exactly this
# tunnel and nothing else (e.g. another ControlMaster session to the same host).
control_path() {
    echo "${XDG_RUNTIME_DIR:-/tmp}/${TUNNEL_NAME}-$1.ctl"
}

# Prints the owning pid, or nothing. Never fails (safe under set -e/pipefail).
port_pid() {
    ss -tlnpH "sport = :$1" 2>/dev/null | grep -oP 'pid=\K[0-9]+' | head -1 || true
}

port_in_use() {
    ss -tlnH "sport = :$1" 2>/dev/null | grep -q .
}

# Prints the process name for a pid, or "unknown".
pid_comm() {
    ps -p "$1" -o comm= 2>/dev/null || echo "unknown"
}

pid_alive() {
    kill -0 "$1" 2>/dev/null
}

pid_exited() {
    ! pid_alive "$1"
}

# Usage: wait_for <tries> <cmd...>
wait_for() {
    local tries="$1"; shift
    for _ in $(seq "${tries}"); do
        "$@" && return 0
        sleep "${POLL_INTERVAL_SECONDS}"
    done
    return 1
}

# `ssh -G` exits 0 for any name, so it cannot tell a typo from an alias. A name
# counts as known when the SSH config maps it to a different HostName, or when
# it resolves on its own.
# ponytail: an alias with no HostName that only resolves through its
# ProxyJump/ProxyCommand is rejected; add HostName to it if that ever bites.
ssh_host_known() {
    local host="$1" configured_hostname
    configured_hostname=$(ssh -G "${host}" 2>/dev/null | awk '$1 == "hostname" { print $2 }')
    if [[ -n "${configured_hostname}" && "${configured_hostname,,}" != "${host,,}" ]]; then
        return 0
    fi
    getent hosts "${host}" >/dev/null 2>&1
}

require_free_port() {
    local port="$1" holder_pid
    port_in_use "${port}" || return 0

    holder_pid=$(port_pid "${port}")
    if [[ -n "${holder_pid}" ]]; then
        die "Port ${port} already in use by pid ${holder_pid} ($(pid_comm "${holder_pid}")). Run '${TUNNEL_NAME} close' first."
    fi
    die "Port ${port} already in use."
}

# Usage: tunnel_open [ssh-host] [local-port] [extra args for forward_flags...]
tunnel_open() {
    local host="${1:-$DEFAULT_HOST}"
    local port="${2:-$DEFAULT_PORT}"
    local ctl forward
    ctl=$(control_path "${port}")
    mapfile -t forward < <(forward_flags "${port}" "${@:3}")

    require_free_port "${port}"

    if ! ssh_host_known "${host}"; then
        die "'${host}' is not an alias in your SSH config and does not resolve as a hostname"
    fi

    # Stale control socket from an unclean exit would make ssh refuse to start.
    [[ -S "${ctl}" ]] && rm -f "${ctl}"

    info "Starting ${TUNNEL_LABEL} via ${BOLD}${host}${RESET} (ssh ${forward[*]})..."

    # -f: background after auth
    # -N: no remote command (just the tunnel)
    # ExitOnForwardFailure: don't silently succeed if the forward can't bind
    # ControlMaster/ControlPath: own control socket so 'close' is clean
    ssh -fN "${forward[@]}" \
        -o ExitOnForwardFailure=yes \
        -o ServerAliveInterval="${SSH_KEEPALIVE_INTERVAL_SECONDS}" \
        -o ServerAliveCountMax="${SSH_KEEPALIVE_MAX_MISSES}" \
        -o ControlMaster=yes \
        -o ControlPath="${ctl}" \
        "${host}"

    if ! wait_for "${LISTEN_POLL_TRIES}" port_in_use "${port}"; then
        die "SSH backgrounded but nothing is listening on :${port}"
    fi

    local pid
    pid=$(port_pid "${port}")
    ok "${TUNNEL_LABEL} alive on :${port} (pid ${pid:-?})"
    echo
    print_connection_hints "${port}"
    echo "  ${YELLOW}Kill:${RESET} ${TUNNEL_NAME} close"
}

# Escalates: control socket, then SIGTERM, then SIGKILL.
stop_tunnel_process() {
    local host="$1" pid="$2" ctl="$3"

    if [[ -S "${ctl}" ]] && ssh -O exit -o ControlPath="${ctl}" "${host}" 2>/dev/null; then
        ok "Sent 'ssh -O exit' via ${ctl}"
    fi
    [[ -n "${pid}" ]] || return 0

    if pid_alive "${pid}"; then
        info "Sending SIGTERM to pid ${pid}"
        kill "${pid}" 2>/dev/null || true
        wait_for "${EXIT_POLL_TRIES}" pid_exited "${pid}" || true
    fi

    if pid_alive "${pid}"; then
        warn "Process still alive, sending SIGKILL"
        kill -9 "${pid}" 2>/dev/null || true
        sleep "${POLL_INTERVAL_SECONDS}"
    fi
}

# Usage: tunnel_close [ssh-host] [local-port]
tunnel_close() {
    local host="${1:-$DEFAULT_HOST}"
    local port="${2:-$DEFAULT_PORT}"
    local ctl pid
    ctl=$(control_path "${port}")
    pid=$(port_pid "${port}")

    if [[ -z "${pid}" ]] && [[ ! -S "${ctl}" ]]; then
        warn "No process listening on :${port} — nothing to kill"
        return 0
    fi

    [[ -n "${pid}" ]] && info "Found ${TUNNEL_LABEL} on :${port} (pid ${pid})"

    stop_tunnel_process "${host}" "${pid}" "${ctl}"
    rm -f "${ctl}"

    if port_in_use "${port}"; then
        die "Port :${port} is still in use"
    fi
    ok "${TUNNEL_LABEL} on :${port} stopped"
}

# Usage: tunnel_status [local-port]
tunnel_status() {
    local port="${1:-$DEFAULT_PORT}"
    local pid comm args

    if ! port_in_use "${port}"; then
        warn "No ${TUNNEL_LABEL} listening on :${port}"
        return 1
    fi

    pid=$(port_pid "${port}")
    if [[ -z "${pid}" ]]; then
        warn "Something is listening on :${port} but its pid isn't visible (not yours?)"
        return 1
    fi

    comm=$(pid_comm "${pid}")
    args=$(ps -p "${pid}" -o args= 2>/dev/null || echo "unknown")

    if [[ "${comm}" != "ssh" ]]; then
        warn "Port :${port} is held by ${BOLD}${comm}${RESET} (pid ${pid}), not an ssh tunnel"
        echo "  ${YELLOW}Process:${RESET} ${args}"
        return 1
    fi

    ok "${TUNNEL_LABEL} alive on :${port} (pid ${pid})"
    echo "  ${YELLOW}Process:${RESET} ${args}"

    if declare -F check_end_to_end >/dev/null; then
        check_end_to_end "${port}"
    fi
}

tunnel_main() {
    local action="${1:-}"
    [[ -z "${action}" ]] && usage
    shift

    case "${action}" in
        open|start|up)         tunnel_open   "$@" ;;
        close|kill|stop|down)  tunnel_close  "$@" ;;
        status)                tunnel_status "$@" ;;
        -h|--help|help)        usage ;;
        *) die "Unknown action: ${action}. Run '${TUNNEL_NAME} help' for usage." ;;
    esac
}
