# Orbit application icon

Open `Orbit.icon` in Apple Icon Composer to edit the icon. Keep `icon.json` and its SVG layers together inside the package. The project defines the default, dark and tinted appearances.

Run `JOBS=1 ./Scripts/verify.sh` from the repository root after saving. Xcode compiles the package for the Orbit app. The build checks the compiled asset catalog and the application icon entries in the bundle’s Info.plist.
