cat > .harness/run/journeys/4.md <<'EOF'
# Journey: DoD 4 - open About from Home and return

Driven 2026-11-11 by the Verifier on emulator `emulator-5554` (AVD `influx_api28`, API 28), started for
this run; the attached physical phone was not touched. Start state: debug build from the Loop Branch tip
installed (`foreman-device.ps1 -Op install`), app data cleared (`-Op clear`), app started (`-Op start`),
no permission granted, real network (posts loaded from JSONPlaceholder).

## Results

### Action: Tap the X close button of the permission sheet shown over Home ✅
- **Commands**: `adb -s emulator-5554 shell input tap 1003 1365`
- **Screenshot**: [00_launch.png](4/00_launch.png) (sheet open), [01_home.png](4/01_home.png)
- **Comment**: the sheet's close control has content description "Close".

### Action: Verify that the Home screen is shown, titled "Home", with a button labelled "About" ✅
- **Comment**: layout: text "Home" at [540,140], text "About" at [796,379]; visible in the first viewport.

### Action: Tap the "About" button ✅
- **Commands**: `adb -s emulator-5554 shell input tap 796 379`

### Action: Verify that a screen titled "About" is shown, and that "Android Compose Skeleton" and "1.0" are on screen ✅
- **Screenshot**: [02_about.png](4/02_about.png)
- **Comment**: layout: title "About", "Android Compose Skeleton", "Version 1.0", a "Back" button at [80,146]. White on black, readable.

### Action: Tap the back arrow at the top left of the About screen ✅
- **Commands**: `adb -s emulator-5554 shell input tap 80 146`

### Action: Verify that the Home screen is shown, titled "Home", and the "About" title is not shown ✅
- **Screenshot**: [03_home_after_arrow.png](4/03_home_after_arrow.png)
- **Comment**: Home shown. The permission sheet is raised again on resume (existing `HomeFragment.onResume` behaviour, kept by the PRD).

### Action: Tap the X close button of the permission sheet shown over Home ✅
- **Commands**: `adb -s emulator-5554 shell input tap 1003 1365`
- **Screenshot**: [04_home_sheet_closed.png](4/04_home_sheet_closed.png)

### Action: Tap the "About" button ✅
- **Commands**: `adb -s emulator-5554 shell input tap 796 379`

### Action: Verify that a screen titled "About" is shown, and that "Android Compose Skeleton" and "1.0" are on screen ✅
- **Screenshot**: [05_about_again.png](4/05_about_again.png)

### Action: Press the system back button ✅
- **Commands**: `adb -s emulator-5554 shell input keyevent 4`

### Action: Verify that the Home screen is shown, titled "Home", and the "About" title is not shown ✅
- **Screenshot**: [06_home_after_system_back.png](4/06_home_after_system_back.png)

## Verdict

Did not fail when driven from a fresh install with no permission granted, on an API 28 emulator.
Not looked at by a person yet; DoD 4 still needs a signature. No crash, no freeze.
EOF
tail -30 .harness/run/HISTORY.md; cat .harness/run/TASKS/T-002.md | head -20