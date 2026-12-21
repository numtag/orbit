# Orbit application icon

Save the project in Apple Icon Composer as `Orbit.icon` and drop the whole package here. Its internal manifest should be at `Resources/Orbit.icon/icon.json`. Keep the referenced layers inside the package.

To hand it over in chat, use Finder’s **Compress “Orbit.icon”** command and attach the resulting ZIP. For a local build, put the uncompressed package here and run `./Scripts/verify.sh` from the project root. Xcode compiles the icon for Orbit and the build checks the asset catalog and bundle metadata. Builds without an icon use the macOS default.

The repository is public. You can test the icon locally before committing it.
