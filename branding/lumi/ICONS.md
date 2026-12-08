# Lumi 流光 · Icons

| Folder | Contents |
|---|---|
| `source/` | SVG masters: `app-icon.svg` (64 px and up), `app-icon-small.svg` (simplified for 16/32 px), `menubar.svg`, `menubar-paused.svg` |
| `app-icon/AppIcon.appiconset/` | Drop into `Assets.xcassets` in Xcode (replaces the existing AppIcon) |
| `app-icon/Lumi.icns` | Ready-made macOS icon file (`CFBundleIconFile`) |
| `app-icon/png/` | Single PNGs, 16–1024 px |
| `menubar/` | Template images for the status bar item, normal and paused, as PDF and PNG @1x/@2x |
| `readme-banner.png` | 1280×640, for the top of README.md and the GitHub social preview |

## Menu bar icon

The file names end in `Template`, so when added to the asset catalog (or loaded with `NSImage(named:)`) macOS treats them as template images and tints them automatically for light/dark menu bars and the highlighted state.

```swift
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
let image = NSImage(named: "LumiStatusTemplate")
image?.isTemplate = true          // make sure, in case it is loaded another way
item.button?.image = image

// when Lumi is paused / Touch Bar not active
item.button?.image = NSImage(named: "LumiStatusPausedTemplate")
```

Glyph size: 18×18 pt. Prefer the PDF (vector) in the asset catalog, with "Preserve Vector Data" on.

## Colours

| | Hex |
|---|---|
| Background (top → bottom) | `#262A33` → `#121418` |
| Lumi blue | `#1E6FD9` |
| Lumi cyan | `#19C2D6` |
| Inactive segment | `#3A404C` |
