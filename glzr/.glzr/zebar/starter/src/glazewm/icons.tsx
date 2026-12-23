export function getBatteryIcon(batteryOutput: any) {
  if (batteryOutput.chargePercent > 90)
    return <i className="nf nf-fa-battery_4" />;
  if (batteryOutput.chargePercent > 70)
    return <i className="nf nf-fa-battery_3" />;
  if (batteryOutput.chargePercent > 40)
    return <i className="nf nf-fa-battery_2" />;
  if (batteryOutput.chargePercent > 20)
    return <i className="nf nf-fa-battery_1" />;
  return <i className="nf nf-fa-battery_0" />;
}
