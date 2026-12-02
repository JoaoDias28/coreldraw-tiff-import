"""Check the additive XSLT on representative Corel menu element layouts."""
import pathlib
import subprocess
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[1] / "src" / "Corel"
FILE = "2cfa7035-cbef-4276-b686-adb4f77c80d6"
COMMAND = "222b2e31-fa9a-4410-9077-7eb1fd32849e"

def apply(name, content):
    result = subprocess.run(
        ["xsltproc", "--nonet", str(ROOT / name), "-"],
        input=content, capture_output=True, check=True,
    )
    return result.stdout

for menu in (
    '<menu><item guidRef="standard-import" /></menu>',
    '<container><item guidRef="standard-import" /></container>',
    '<container><container modeID="a"><item guidRef="standard-import" /></container>'
    '<container modeID="b"><item guidRef="standard-import" /></container></container>',
):
    source = f'''<uiConfig lang="pt-PT"><items><itemData guid="standard-import"/></items>
        <commandBars><commandBarData guid="{FILE}">{menu}</commandBarData>
        <commandBarData guid="edit"><menu><item guidRef="edit-item"/></menu></commandBarData>
        </commandBars><frame marker="custom"/></uiConfig>'''.encode()
    xml = apply("AppUI.xslt", source)
    xml = apply("AppUI.xslt", xml)
    xml = apply("UserUI.xslt", xml)
    xml = apply("UserUI.xslt", xml)
    tree = ET.fromstring(xml)
    assert tree.attrib["lang"] == "pt-PT"
    assert tree.find("./frame").attrib["marker"] == "custom"
    item_data = tree.findall(f"./items/itemData[@guid='{COMMAND}']")
    assert len(item_data) == 1
    assert item_data[0].attrib["dynamicCommand"] == "ImportarTIFF.TiffImport.ImportarComoTIFF"
    target = tree.find(f"./commandBars/commandBarData[@guid='{FILE}']")
    imports = target.findall(".//item[@guidRef='standard-import']")
    assert len(imports) == menu.count("standard-import")
    assert len(target.findall(f".//item[@guidRef='{COMMAND}']")) == len(imports)
    unrelated = tree.find("./commandBars/commandBarData[@guid='edit']")
    assert [item.attrib["guidRef"] for item in unrelated.findall(".//item")] == ["edit-item"]

print("Menu XSLT checks passed.")
