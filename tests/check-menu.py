"""Check placement and upgrades on representative Corel menu layouts."""
import pathlib
import subprocess
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[1] / "src" / "Corel"
FILE = "2cfa7035-cbef-4276-b686-adb4f77c80d6"
COMMAND = "222b2e31-fa9a-4410-9077-7eb1fd32849e"
EDITABLE = "146855cf-2bd4-45f9-91a6-f006ddadf23a"
IMPORT = "785c273f-c462-4f02-9ee4-c354018e0878"
OPEN = "f5a570a9-645e-4abb-a70b-6a45e2a18ef2"
NEW = "fa65d0c1-879b-4ef5-9465-af09e00e91ab"

def apply(name, content):
    result = subprocess.run(
        ["xsltproc", "--nonet", str(ROOT / name), "-"],
        input=content, capture_output=True, check=True,
    )
    return result.stdout

def item(guid):
    return f'<item guidRef="{guid}"/>'


def check_menu(menu, expected, custom_items=""):
    source = f'''<uiConfig lang="pt-PT"><items><itemData guid="{IMPORT}"/>{custom_items}</items>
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
    editable = tree.findall(f"./items/itemData[@guid='{EDITABLE}']")
    assert len(editable) == 1
    assert editable[0].attrib["dynamicCommand"] == "ImportarTIFF.TiffImport.ImportarPDFEditavel"
    target = tree.find(f"./commandBars/commandBarData[@guid='{FILE}']")
    assert [entry.attrib["guidRef"] for entry in target.findall(".//item")] == expected
    unrelated = tree.find("./commandBars/commandBarData[@guid='edit']")
    assert [item.attrib["guidRef"] for item in unrelated.findall(".//item")] == ["edit-item"]
    return target


for tag in ("menu", "container"):
    check_menu(f"<{tag}>{item(OPEN)}{item(IMPORT)}{item('export')}</{tag}>",
               [OPEN, IMPORT, COMMAND, EDITABLE, "export"])

check_menu(
    f'<container><container modeID="a">{item(IMPORT.upper())}{item("export")}</container>'
    f'<container modeID="b">{item(OPEN)}{item("save")}</container></container>',
    [IMPORT.upper(), COMMAND, EDITABLE, "export", OPEN, COMMAND, EDITABLE, "save"],
)
check_menu(f"<menu>{item('custom')}{item('exit')}</menu>", [COMMAND, EDITABLE, "custom", "exit"])
check_menu(f"<menu>{item(NEW)}{item('exit')}{item(COMMAND)}</menu>", [NEW, COMMAND, EDITABLE, "exit"])
upgraded = check_menu(
    f'<menu>{item(IMPORT)}{item("exit")}<item guidRef="{COMMAND}" itemFace="textOnly"/></menu>',
    [IMPORT, COMMAND, EDITABLE, "exit"],
)
assert upgraded.find(f".//item[@guidRef='{COMMAND}']").attrib["itemFace"] == "textOnly"
check_menu(
    f"<menu>{item(OPEN)}{item('custom')}{item('exit')}{item('manual-tiff')}{item(COMMAND)}{item(EDITABLE)}</menu>",
    [OPEN, "manual-tiff", EDITABLE, "custom", "exit"],
    '<itemData guid="manual-tiff" dynamicCommand="ImportarTIFF.TiffImport.ImportarComoTIFF"/>',
)

print("Menu XSLT checks passed.")
