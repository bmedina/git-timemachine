light_icon.svg is the original source design.
TimeLapse.icon is a file saved by Apple's Icon Composer (https://developer.apple.com/icon-composer/)

To recreate TimeLapse.icon, create a new icon in Icon Composer, and drag the svg onto the canvas.

TimeLapse-macOS-Default-1024x1024@1x.png is Icon Composer png output. To recreate:
- Open TimeLapse.icon in Icon Composer
- File>Export
- For Platform, choose macOS pre-Tahoe.

Someday, recreate this for Tahoe (Platform = iOS/macOS). Tahoe icons are bigger and look strange on macOS 15.

The actual file used in the app bundle is AppIcon.icns. Generate this from TimeLapse-macOS-Default-1024x1024@1x.png by:
- make icns
OR
- scripts/make_icns.sh Resources/TimeLapse-macOS-Default-1024x1024@1x.png