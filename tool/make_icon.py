# アプリアイコン（1024×1024）を描くスクリプト。
# 使い方: python3 tool/make_icon.py assets/icon/app_icon.png のあと dart run flutter_launcher_icons
import sys
from PIL import Image, ImageDraw
S = 4096          # 描画は4倍で行い、最後に縮小してなめらかにする
k = S / 1024
bg = (255, 255, 255)   # 地：白
fg = (24, 167, 131)    # 絵柄：緑 #18A783
img = Image.new("RGB", (S, S), bg)
d = ImageDraw.Draw(img)
def r(v): return int(v * k)
# カレンダー本体：絵柄の色で角丸四角を塗り、内側を地の色でくり抜いて枠にする
x0, y0, x1, y1 = r(232), r(282), r(792), r(812)
w = r(56)
d.rounded_rectangle([x0, y0, x1, y1], radius=r(96), fill=fg)
d.rounded_rectangle([x0 + w, r(440), x1 - w, y1 - w], radius=r(44), fill=bg)
# リング（上に飛び出す2本）
for cx in (r(392), r(632)):
    d.rounded_rectangle([cx - r(30), r(200), cx + r(30), r(340)], radius=r(30), fill=fg)
    d.rounded_rectangle([cx - r(14), r(300), cx + r(14), r(330)], radius=r(14), fill=bg)
# チェックマーク
pts = [(r(372), r(620)), (r(478), r(722)), (r(668), r(522))]
d.line(pts, fill=fg, width=r(64), joint="curve")
for (px, py) in (pts[0], pts[2]):
    d.ellipse([px - r(32), py - r(32), px + r(32), py + r(32)], fill=fg)
img = img.resize((1024, 1024), Image.LANCZOS)
img.save(sys.argv[1])
print("saved", img.size, img.mode)
