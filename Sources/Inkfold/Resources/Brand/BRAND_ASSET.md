# Inkfold 应用图标

由图像生成模型按深色折页参考图绘制。左页用石墨黑和低调的银灰 `#` 表示 Markdown 源码，右页用暖白纸面和三条短线表示预览。中缝保留窄高光，炭黑圆角底板外保留透明边距。图标反读后在 32 和 64 像素下检查，折页边界和标记均可辨。

- 发布母图为 `InkfoldIconSource.png`，1024 × 1024 PNG，保留 Alpha 通道。
- 应用图标为 `Inkfold.icns`。从项目根目录运行 `zsh scripts/package_app_icon.sh`，生成 16–1024 像素的系统图标资源。

## 生成提示词

```text
Use case: logo-brand. Redraw the attached visual reference as the production macOS app icon for Inkfold, a local Markdown editor. The attachment is the target composition. Match its single upright folded sheet (two broad trapezoid faces, vertical spine in the middle, exterior corners softly rounded; top outer edges slope down outward and bottom outer edges slope up outward), low-key lighting and matte materials. On the left: dark graphite, one medium muted silver Markdown "#" with four clear rounded strokes and a subtle diagonal band of diffuse light. On the right: warm ivory with three rounded taupe strokes that follow the page perspective, third shorter. Keep the clean narrow bright seam and restrained inner shadow; clear small-size readability. Package it naturally on one slightly raised deep-charcoal macOS rounded-square tile with soft corners, only a very subtle brushed grain and vignette, not a glossy rim. Square 1024 by 1024 composition, tile exactly centered with about 7% transparent outer margin (all corners genuine clean alpha), book centered on the tile, roughly 73% of the overall canvas width. The left dark sheet must remain distinguishable from the background at 32px, with a slight value lift at the outer edge. Stay close to the reference: no duplicate pages, no page curl, no frames, no text except the exact "#", no gray or cream outer tile, no additional ornament. Deliver a single flat-on app-icon asset, not a product presentation or an icon sheet.
```
