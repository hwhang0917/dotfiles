# Neovim Configuration

![nvim-screenshot](assets/screenshot.png)

<a href="https://dotfyle.com/hwhang0917/nvim"><img src="https://dotfyle.com/hwhang0917/nvim/badges/plugins?style=flat" /></a>
<a href="https://dotfyle.com/hwhang0917/nvim"><img src="https://dotfyle.com/hwhang0917/nvim/badges/leaderkey?style=flat" /></a>
<a href="https://dotfyle.com/hwhang0917/nvim"><img src="https://dotfyle.com/hwhang0917/nvim/badges/plugin-manager?style=flat" /></a>

> My Neovim Configuration file inspired by [Andrew Courter](https://www.youtube.com/@ascourter) and [ThePrimeagen](https://www.youtube.com/ThePrimeagen)

## Fonts

- [FiraCode Nerd Font Mono](https://www.nerdfonts.com/)

## Requirement

- [Neovim ^0.12.0](https://neovim.io/)
- [Git ^2.49.0](https://git-scm.com/)
- [Node.js ^22.16.0](https://nodejs.org/en/)

## Setup Guide

1. Remove or backup previous nvim Configuration

2. Clone this repository

- Windows

  ```sh
  git clone https://github.com/hwhang0917/nvim.git %localappdata%/nvim
  ```

- Unix-Like

  ```sh
  git clone https://github.com/hwhang0917/nvim.git ~/.config/nvim
  ```

## Local Configuration

Machine-specific settings (colorscheme, transparency) are stored in a gitignored file.

```sh
cp lua/runfridge/local.lua.example lua/runfridge/local.lua
```

Edit `local.lua` to match your setup:

```lua
return {
    theme = "rose-pine",
    transparent = true,
}
```

Available themes are listed in `local.lua.example`.

## Testing with Docker

You can test the configuration in a clean Arch Linux container without affecting your local setup.

```sh
docker compose run --rm nvim
```

First run installs system dependencies and bootstraps plugins. Subsequent runs are faster thanks to cached volumes.
