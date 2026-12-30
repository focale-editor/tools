"""Refresh the bundled CJK subsets from NotoSansCJK-VF.ttc with fontTools."""

from argparse import ArgumentParser
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[1]
FACES = {"ja": "JP", "zh-Hans": "SC", "zh-Hant": "TC"}


def generate(collection: Path, language: str, face: str):
    """Preserve regional glyph forms in the matching locale."""
    text = "".join(
        path.read_text()
        for folder in ("apps", "packages")
        for path in (ROOT / folder).glob(f"*/lib/i18n/{language}/*.json")
    )
    text += "日本語简体中文繁體中文画像写真圖片照片文件檔案图像圖像测试測試テストロゴ"
    index = {"JP": 0, "SC": 2, "TC": 3}[face]
    font = TTFont(collection, fontNumber=index, recalcTimestamp=False)
    if font["name"].getDebugName(1) != f"Noto Sans CJK {face}":
        raise ValueError(f"Unexpected font at index {index}")
    options = subset.Options()
    options.layout_features = []
    options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]
    subsetter = subset.Subsetter(options)
    subsetter.populate(text="".join(c for c in text if ord(c) >= 0x3000))
    subsetter.subset(font)
    instantiateVariableFont(font, {"wght": 400}, inplace=True)
    family = f"Tools {face}"
    for record in font["name"].names:
        if record.nameID in (1, 3, 4, 6):
            name = family.replace(" ", "") if record.nameID == 6 else family
            record.string = name.encode(record.getEncoding())
    font.save(ROOT / f"packages/focale_tools/assets/fonts/{face}.ttf")


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("collection", type=Path)
    args = parser.parse_args()
    for lang, region in FACES.items():
        generate(args.collection, lang, region)
