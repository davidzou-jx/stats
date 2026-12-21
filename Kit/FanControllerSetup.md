# FanController setup for Stats

Stats uses the standalone `fancontrold` service for fan writes. The app does not bundle, register, or update a privileged helper.

## Install the local controller

1. In Stats, select Automatic fan control and quit the app.
2. Build and stage the sibling `fan-controller` project:

       cd /path/to/fan-controller
       swift test
       ./scripts/stage.sh

3. Verify that fan control is automatic, then remove any legacy Stats SMC helper:

       sudo launchctl bootout system/eu.exelban.Stats.SMC.Helper 2>/dev/null || true
       sudo launchctl bootout system/eu.exelban.Stats.SMC.Helper.Local 2>/dev/null || true
       sudo rm -f /Library/LaunchDaemons/eu.exelban.Stats.SMC.Helper.plist
       sudo rm -f /Library/LaunchDaemons/eu.exelban.Stats.SMC.Helper.Local.plist
       sudo rm -f /Library/PrivilegedHelperTools/eu.exelban.Stats.SMC.Helper

   Do not continue unless both `launchctl print system/eu.exelban.Stats.SMC.Helper` and `launchctl print system/eu.exelban.Stats.SMC.Helper.Local` report that the services cannot be found.
4. Install the staged service for your account:

       cd dist/FanController
       sudo ./scripts/install.sh --allow-user "$USER"

5. Verify the service before opening Stats:

       fanctl doctor
       fanctl status

The installer uses ad-hoc signatures by default, so an Apple Developer account is not required for a local build. The root-owned launch daemon authenticates clients by Unix user ID and grants only one expiring control lease at a time.

For live acceptance, rollback, and conflict-removal steps, read `docs/SWITCHOVER.md` in the FanController distribution.

## Energy mode

The battery popup's Energy mode switch (Low Power, Automatic, High Power) needs FanController 1.2.0 or later. Apple has no public API for changing the mode, so Stats asks `fancontrold` to run `pmset powermode` as root. The switch applies to the current power source. High Power appears only on Macs that support it.

Viewing the mode needs no FanController: Stats reads it itself and shows each power source's mode in the popup, the one in effect now highlighted. Low Power is mint, Automatic blue and High Power purple. In Low Power and High Power the menu bar battery and the popup's battery drawing take that color; turn off "Color by energy mode" in the battery widget's settings to keep the normal colors.

If the popup says to update FanController, run steps 2 and 4 again. The installer restores automatic fan control during the upgrade. Then confirm the new service:

    fanctl status        # reports fancontrold 1.2.0
    fanctl power         # shows the mode for battery and AC

Energy mode needs no fan lease. Its failures never affect fan control.

## Rolling temperature averages

New configurations use a 15-second rolling average of Hottest CPU for Performance, 20 seconds for both Average CPU and Tp04 in Balanced, and 30 seconds for Average CPU in Quiet. Brief builds have less effect on fan speed. After startup or wake, each average uses the samples available so far.

Each averaged CPU curve has a second rule for the same sensor using its live temperature. Above 85 °C the live rule raises the minimum target, reaching the curve's top speed at 95 °C (90 °C for Quiet). The higher target wins. Keep this live rule when tuning the averaging window.

When Stats detects a Palm Rest sensor (`Ts0P`) during configuration creation, Performance also uses its 30-second average. The ventilation target rises from 3,200 RPM at 30 °C to 4,000 at 32 °C, 4,500 at 34 °C and 4,800 at 36 °C. Above 36 °C this rule stays at 4,800 RPM. CPU and app rules can still request more cooling.

Use the exact capitalization of a `sensor` key. Some Macs report both `Ts0P` (Palm Rest) and `TS0P` (a different sensor). Stats keeps their readings and rolling averages separate even if one disappears. Legacy lowercase keys work only when the match is unambiguous. For compatibility with older builds, use `"sensorName": "Palm Rest"` in place of `"sensor": "Ts0P"`.

Stats reads saved profiles on each sensor update. Changes to the built-in defaults only affect newly created files.

Temperature rules in `~/Library/Application Support/Stats/fan-curve.json` can opt into an in-memory rolling average with `averageSeconds`:

```json
{
  "sensorName": "Average CPU",
  "averageSeconds": 30,
  "points": [
    { "temp": 55, "speed": 2400 },
    { "temp": 75, "speed": 4500 }
  ]
}
```

The window must be between 1 and 3600 seconds. Omitting `averageSeconds` keeps the rule on the live reading. Each configured average is also published as a computed temperature sensor, such as `Average CPU (30s average)`, for widgets, notifications, and other sensor views.

## Usage-based fan curves

Add `usageRules` alongside `temperatureRules` inside any profile in `fan-curve.json`. Each rule uses a `source` of `cpu`, `gpu`, or `ram` and percentage-based `usage` points (0–100). Speeds are RPM, and the highest target across temperature, usage, and matching app rules wins:

```json
{
  "activeProfile": "Balanced",
  "profiles": [{
    "name": "Balanced",
    "temperatureRules": [{
      "sensorName": "Average CPU",
      "points": [{ "temp": 55, "speed": 2400 }, { "temp": 85, "speed": 5000 }]
    }],
    "usageRules": [{
      "source": "cpu",
      "points": [{ "usage": 20, "speed": 2400 }, { "usage": 80, "speed": 5000 }]
    }],
    "appRules": []
  }]
}
```

A profile may use only usage rules, or combine them with temperature rules. Usage comes from the enabled CPU, GPU, and RAM modules' live readers; `gpu` follows the GPU selected in Stats. If any configured source is unavailable or stale, custom fan control stops and automatic control is restored. An app rule does not bypass this safety check. Points are linearly interpolated and clamped at their endpoints, just like temperature points.
