---
version: 1
slug: "lib-screens-dashboard-screen-dart"
primary_target: "lib/screens/dashboard_screen.dart"
related_targets: ["lib/screens/main_shell.dart","lib/theme/app_theme.dart","lib/screens/timetable_screen.dart"]
---

## Direction contract

THESIS: The lab reads like the phone's weather app: one big temperature and one status pill tell the room's state at a glance. It refuses the default grid of equal grey sensor tiles where nothing leads.

OWN-WORLD: A plain, calm page on a cool grey ground (#F4F6F9) with white rounded panels (radius 20) and deep navy ink (#14304D). The user rejected full-page colour as messy. Colour appears only where it carries meaning: the status pill (green Safe, amber Check needed, red Danger), the warning strip (pale red or amber), and the dashed red alarm line on the smoke chart. University blue (#1679B3) marks actions and selection.

STORY: A technician or student opens the app and knows in one second whether the lab is safe, what class is on, and whether the fan and lights are doing their job. Then they tap Control to switch something.

FIRST VIEWPORT: Weather-app hierarchy on a plain page, kept to as few things as possible. It shows the board source line and the light/dark switch, the lab name and time centred, the temperature at 104sp light weight in navy, and the status pill ("● Safe · in use") with one plain sentence. A pale warning strip appears only when alerts are open, with "View all alerts". Then come one white panel for the class now and next, the smoke panel with its dashed alarm line (the signature move: a dashed line where something happens), one row of three tiles (humidity, light, people), and a camera row. The Material 3 NavigationBar has 5 destinations.

SCHEDULE: The Schedule tab opens with an MRT arrival board (the user's pick from round 1). It is a navy (#0D2340) panel with amber NOW / NEXT labels, the class name, the end or start time, and "in 3 h 18 min". The week's list sits below it.

FORM: Weather-app world, safer re-roll round 3, grounded candidate 2 of 3, fused with the health-card smoke chart the user praised. seed:9aee11ef00e94232

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
