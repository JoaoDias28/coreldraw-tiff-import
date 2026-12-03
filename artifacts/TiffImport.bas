Attribute VB_Name = "TiffImport"
Option Explicit

Private Const CommandTitle As String = "Importar como TIFF..."
Private Const EditableTitle As String = "Importar PDF editável..."
Private Const HelperKey As String = "HKLM\Software\ImportarTIFF\CorelDRAW\Helper"
Private Const UnicodeText As Long = -1

Private Type GuidValue
    Data1 As Long
    Data2 As Integer
    Data3 As Integer
    Data4(0 To 7) As Byte
End Type

Private Declare PtrSafe Function CoCreateGuid Lib "ole32" (ByRef value As GuidValue) As Long
Private Declare PtrSafe Function StringFromGUID2 Lib "ole32" (ByRef value As GuidValue, _
    ByVal buffer As LongPtr, ByVal bufferLength As Long) As Long
Private Declare PtrSafe Function GetActiveWindow Lib "user32" () As LongPtr

Private Type ChildProcess
    Process As LongPtr
    Thread As LongPtr
    ProcessId As Long
    ThreadId As Long
End Type

Private Declare PtrSafe Function CreateProcessW Lib "kernel32" (ByVal applicationName As LongPtr, _
    ByVal commandLine As LongPtr, ByVal processAttributes As LongPtr, ByVal threadAttributes As LongPtr, _
    ByVal inheritHandles As Long, ByVal creationFlags As Long, ByVal environment As LongPtr, _
    ByVal currentDirectory As LongPtr, ByRef startup As Any, ByRef child As ChildProcess) As Long
Private Declare PtrSafe Function WaitForSingleObject Lib "kernel32" (ByVal handle As LongPtr, _
    ByVal milliseconds As Long) As Long
Private Declare PtrSafe Function GetExitCodeProcess Lib "kernel32" (ByVal handle As LongPtr, _
    ByRef exitCode As Long) As Long
Private Declare PtrSafe Function CloseHandle Lib "kernel32" (ByVal handle As LongPtr) As Long
Private Declare PtrSafe Function EnableWindow Lib "user32" (ByVal handle As LongPtr, ByVal enabled As Long) As Long
Private Declare PtrSafe Function IsWindowEnabled Lib "user32" (ByVal handle As LongPtr) As Long
Private Declare PtrSafe Function SetForegroundWindow Lib "user32" (ByVal handle As LongPtr) As Long

Public Sub ImportarComoTIFF()
    RunImport False
End Sub

Public Sub ImportarPDFEditavel()
    RunImport True
End Sub

Private Sub RunImport(ByVal editable As Boolean)
    Static busy As Boolean
    Dim doc As Document, activeTarget As Page
    Dim files As Object, runner As Object
    Dim helper As String, taskId As String, job As String, mode As String, title As String
    Dim status As Long, failure As String, jobCreated As Boolean
    Dim targetIndex As Long, pageCount As Long

    If busy Then Exit Sub
    If Not editable And Application.Documents.Count = 0 Then
        MsgBox "Abra ou crie um documento antes de importar.", vbInformation, CommandTitle
        Exit Sub
    End If

    busy = True
    On Error GoTo Failed
    title = CommandTitle
    If editable Then
        title = EditableTitle
        mode = "editable"
    End If
    If Application.Documents.Count > 0 Then
        Set doc = Application.ActiveDocument
        targetIndex = doc.ActivePage.Index
        pageCount = doc.Pages.Count
    Else
        mode = "editable-new"
    End If
    Set files = CreateObject("Scripting.FileSystemObject")
    Set runner = CreateObject("WScript.Shell")
    helper = GetHelperPath(runner)
    If Len(helper) = 0 Or Not files.FileExists(helper) Then
        Err.Raise vbObjectError + 1201, , "Execute novamente o instalador de Importar como TIFF para reparar a extensão."
    End If

    taskId = NewGuid()
    job = files.BuildPath(files.GetSpecialFolder(2).Path, "ImportarTIFF-" & taskId)
    files.CreateFolder job
    jobCreated = True

    status = RunHelper(helper, taskId, GetActiveWindow(), mode)
    Select Case status
        Case 0
            If Not doc Is Nothing Then
                If Application.Documents.Count = 0 Then
                    Err.Raise vbObjectError + 1202, , "O documento de destino foi fechado antes da importação."
                End If
                If Not (Application.ActiveDocument Is doc) Then
                    Err.Raise vbObjectError + 1203, , "O documento de destino mudou. Repita a importação no documento pretendido."
                End If
                ' CorelDRAW can return a different Page object for the same page.
                Set activeTarget = doc.ActivePage
                If doc.Pages.Count <> pageCount Or activeTarget.Index <> targetIndex Then
                    Err.Raise vbObjectError + 1214, , "A página de destino mudou. Repita a importação na página pretendida."
                End If
            End If
            If editable Then
                ImportEditableBatch doc, activeTarget, files, job
            Else
                ImportBatch doc, activeTarget, files, job
            End If
        Case 1, 3
            ' The helper has handled cancellation or shown the conversion error.
        Case Else
            Err.Raise vbObjectError + 1204, , "Não foi possível iniciar a conversão. Execute novamente o instalador."
    End Select
    GoTo CleanUp

Failed:
    failure = Err.Description
CleanUp:
    On Error Resume Next
    If jobCreated Then
        If files.FolderExists(job) Then files.DeleteFolder job, True
    End If
    busy = False
    On Error GoTo 0
    If Len(failure) > 0 Then MsgBox failure, vbExclamation, title
End Sub

Private Sub ImportBatch(ByVal doc As Document, ByVal originalPage As Page, ByVal files As Object, ByVal job As String)
    Dim fields As Variant, rows As Collection
    Dim target As Page, ownLayer As Layer, bitmap As Shape, options As New StructImportOptions
    Dim batchLayer As Layer, importedLayer As Layer, originalSelection As ShapeRange, selection As ShapeRange
    Dim layout As Long, dpi As Long, index As Long, priorPageCount As Long, priorShapeCount As Long
    Dim openGroup As Boolean, priorOptimization As Boolean
    Dim x As Double, y As Double, width As Double, height As Double
    Dim blockWidth As Double, blockHeight As Double, gap As Double, tolerance As Double
    Dim failure As String, cleanupFailed As Boolean

    On Error GoTo Failed
    priorOptimization = Application.Optimization
    Set rows = ReadResult(doc, files, job, False, layout, dpi)
    gap = doc.ToUnits(5, cdrMillimeter)
    tolerance = doc.ToUnits(1.1 / dpi, cdrInch)
    For Each fields In rows
        If layout = 0 Then
            blockWidth = blockWidth + fields(1) + gap
            If fields(2) > blockHeight Then blockHeight = fields(2)
        ElseIf layout = 1 Then
            blockHeight = blockHeight + fields(2) + gap
            If fields(1) > blockWidth Then blockWidth = fields(1)
        End If
    Next fields
    If layout = 0 Then blockWidth = blockWidth - gap
    If layout = 1 Then blockHeight = blockHeight - gap

    If layout <> 2 Then
        x = originalPage.LeftX
        y = originalPage.TopY
        FindClearPosition originalPage, layout, blockWidth, blockHeight, gap, x, y
        If x > originalPage.LeftX Or y < originalPage.TopY Then
            If MsgBox("A zona de colocação tem objetos. Os TIFF serão colocados ao lado ou abaixo, " & _
                "podendo ficar fora da área imprimível. Continuar?", _
                vbQuestion Or vbYesNo Or vbDefaultButton2, CommandTitle) <> vbYes Then Exit Sub
        End If
    End If

    priorPageCount = doc.Pages.Count
    Set originalSelection = doc.SelectionRange
    doc.BeginCommandGroup CommandTitle
    openGroup = True
    Application.Optimization = True

    options.Mode = cdrImportFull
    options.LinkBitmapExternally = False
    options.UseOPILinks = False
    Set target = originalPage
    If layout <> 2 Then
        Set batchLayer = CreateImportLayer(target)
        Set ownLayer = batchLayer
    End If

    For index = 1 To rows.Count
        fields = rows(index)
        width = fields(1)
        height = fields(2)
        If layout = 2 Then
            Set target = doc.AddPagesEx(1, width, height)
            target.Activate
            If Abs(target.SizeWidth - width) > tolerance Or Abs(target.SizeHeight - height) > tolerance Then
                Err.Raise vbObjectError + 1205, , "O CorelDRAW não aceitou as dimensões da nova página."
            End If
            x = target.LeftX
            y = target.TopY
            FindClearPosition target, 2, width, height, 0, x, y
            Set ownLayer = CreateImportLayer(target)
        End If

        doc.ClearSelection
        priorShapeCount = ownLayer.Shapes.Count
        ownLayer.Import CStr(fields(0)), cdrTIFF, options
        Set selection = doc.SelectionRange
        If ownLayer.Shapes.Count <> priorShapeCount + 1 Or selection.Count <> 1 Then
            Err.Raise vbObjectError + 1206, , "O filtro TIFF não devolveu uma única imagem incorporada."
        End If
        Set bitmap = selection(1)
        Set importedLayer = bitmap.Layer
        If bitmap.Type <> cdrBitmapShape Or importedLayer.Name <> ownLayer.Name Or _
                importedLayer.Page.Index <> target.Index Then
            Err.Raise vbObjectError + 1207, , "O ficheiro importado não é uma imagem bitmap."
        End If
        If Abs(bitmap.SizeWidth - width) > tolerance Or Abs(bitmap.SizeHeight - height) > tolerance Then
            Err.Raise vbObjectError + 1208, , "O CorelDRAW alterou as dimensões físicas durante a importação."
        End If

        ' Snap the bitmap's bounds to the exact physical page box, within TIFF pixel rounding.
        bitmap.SetSize width, height
        bitmap.Move x - bitmap.LeftX, y - bitmap.TopY
        If Abs(bitmap.LeftX - x) > tolerance Or Abs(bitmap.TopY - y) > tolerance Or _
                Abs(bitmap.SizeWidth - width) > tolerance Or Abs(bitmap.SizeHeight - height) > tolerance Then
            Err.Raise vbObjectError + 1209, , "O CorelDRAW não conseguiu colocar a imagem no local previsto."
        End If
        If layout = 0 Then x = x + bitmap.SizeWidth + gap
        If layout = 1 Then y = y - bitmap.SizeHeight - gap
    Next index

    doc.EndCommandGroup
    openGroup = False
    Application.Optimization = priorOptimization
    Application.ActiveWindow.Refresh
    Exit Sub

Failed:
    failure = Err.Description
    On Error Resume Next
    If openGroup Then
        If Not batchLayer Is Nothing Then
            Err.Clear
            batchLayer.Delete
            If Err.Number <> 0 Then cleanupFailed = True
        End If
        If layout = 2 Then
            For index = doc.Pages.Count To priorPageCount + 1 Step -1
                Err.Clear
                doc.Pages(index).Delete
                If Err.Number <> 0 Then cleanupFailed = True
            Next index
        End If
        originalPage.Activate
        doc.ClearSelection
        If Not originalSelection Is Nothing Then originalSelection.CreateSelection
        Err.Clear
        doc.EndCommandGroup
        If Err.Number <> 0 Then cleanupFailed = True
    End If
    Application.Optimization = priorOptimization
    Application.ActiveWindow.Refresh
    On Error GoTo 0
    If cleanupFailed Then failure = failure & vbCrLf & _
        "O CorelDRAW não confirmou a remoção de todas as alterações. Verifique o documento e use Ctrl+Z se necessário."
    If Len(failure) > 0 Then Err.Raise vbObjectError + 1210, , failure
End Sub

Private Function ReadResult(ByVal doc As Document, ByVal files As Object, ByVal job As String, _
    ByVal editable As Boolean, ByRef layout As Long, ByRef dpi As Long) As Collection
    Dim stream As Object, header As Variant, fields As Variant, rows As New Collection
    Dim pattern As String, failure As String

    On Error GoTo Failed
    Set stream = files.OpenTextFile(files.BuildPath(job, "resultado.txt"), 1, False, UnicodeText)
    header = Split(stream.ReadLine, vbTab)
    If UBound(header) <> 1 Then InvalidManifest
    layout = CLng(header(0))
    dpi = CLng(header(1))
    If editable Then
        If layout < 0 Or layout > 3 Or dpi <> 0 Then InvalidManifest
        pattern = "pdf-*-####.pdf"
    Else
        If layout < 0 Or layout > 2 Or dpi < 72 Or dpi > 1200 Then InvalidManifest
        pattern = "tiff-*-####.tif"
    End If
    Do Until stream.AtEndOfStream
        fields = Split(stream.ReadLine, vbTab)
        If UBound(fields) <> 2 Then InvalidManifest
        If Not (fields(0) Like pattern) Or fields(0) <> files.GetFileName(fields(0)) Then InvalidManifest
        fields(0) = files.BuildPath(job, fields(0))
        If Not files.FileExists(fields(0)) Then InvalidManifest
        ' Val deliberately uses the dot from the invariant manifest.
        fields(1) = Val(fields(1)) / 72#
        fields(2) = Val(fields(2)) / 72#
        If Not doc Is Nothing Then
            fields(1) = doc.ToUnits(fields(1), cdrInch)
            fields(2) = doc.ToUnits(fields(2), cdrInch)
        End If
        If fields(1) <= 0 Or fields(2) <= 0 Then InvalidManifest
        rows.Add fields
    Loop
    If rows.Count = 0 Then InvalidManifest
    stream.Close
    Set ReadResult = rows
    Exit Function

Failed:
    failure = Err.Description
    On Error Resume Next
    If Not stream Is Nothing Then stream.Close
    On Error GoTo 0
    Err.Raise vbObjectError + 1213, , failure
End Function

Private Sub ImportEditableBatch(ByVal doc As Document, ByVal originalPage As Page, ByVal files As Object, ByVal job As String)
    Dim rows As Collection, layers As New Collection, sizes As New Collection
    Dim fields As Variant, size As Variant, target As Page, ownLayer As Layer, objects As ShapeRange
    Dim originalSelection As ShapeRange, ignoredLayers As Object
    Dim layout As Long, dpi As Long, index As Long, priorPageCount As Long
    Dim x As Double, y As Double, width As Double, height As Double, gap As Double
    Dim left As Double, bottom As Double, artWidth As Double, artHeight As Double
    Dim blockWidth As Double, blockHeight As Double
    Dim openGroup As Boolean, cleanupFailed As Boolean, failure As String

    On Error GoTo Failed
    Set rows = ReadResult(Nothing, files, job, True, layout, dpi)
    If layout = 3 Then
        ImportEditableDocuments rows, doc
        Exit Sub
    End If
    If doc Is Nothing Then InvalidManifest

    gap = doc.ToUnits(5, cdrMillimeter)
    priorPageCount = doc.Pages.Count
    Set originalSelection = doc.SelectionRange
    Set ignoredLayers = CreateObject("Scripting.Dictionary")
    ignoredLayers.CompareMode = vbTextCompare
    Set target = originalPage
    doc.BeginCommandGroup EditableTitle
    openGroup = True

    For Each fields In rows
        width = doc.ToUnits(fields(1), cdrInch)
        height = doc.ToUnits(fields(2), cdrInch)
        If layout = 2 Then
            Set target = doc.AddPagesEx(1, width, height)
            target.Activate
            If Not PageSizeMatches(doc, target, width, height) Then
                Err.Raise vbObjectError + 1205, , "O CorelDRAW não aceitou as dimensões da nova página."
            End If
            x = target.LeftX
            y = target.TopY
            FindClearPosition target, 2, width, height, 0, x, y
        End If

        Set ownLayer = CreateImportLayer(target, "PDF importado")
        layers.Add ownLayer
        ImportEditableLayer doc, ownLayer, CStr(fields(0))
        If layout = 2 Then
            MoveArtwork ownLayer, x, y
        Else
            ignoredLayers.Add ownLayer.Name, True
            Set objects = ownLayer.Shapes.All
            If objects.Count > 0 Then
                objects.GetBoundingBox left, bottom, artWidth, artHeight, True
                If artWidth > width Then width = artWidth
                If artHeight > height Then height = artHeight
            End If
            sizes.Add Array(width, height)
            If layout = 0 Then
                blockWidth = blockWidth + width + gap
                If height > blockHeight Then blockHeight = height
            Else
                blockHeight = blockHeight + height + gap
                If width > blockWidth Then blockWidth = width
            End If
        End If
    Next fields

    If layout <> 2 Then
        If layout = 0 Then blockWidth = blockWidth - gap
        If layout = 1 Then blockHeight = blockHeight - gap
        x = originalPage.LeftX
        y = originalPage.TopY
        FindClearPosition originalPage, layout, blockWidth, blockHeight, gap, x, y, ignoredLayers
        If x + blockWidth > originalPage.LeftX + originalPage.SizeWidth Or _
                y - blockHeight < originalPage.TopY - originalPage.SizeHeight Then
            If MsgBox("A disposição coloca alguns objetos fora da página. Continuar?", _
                vbQuestion Or vbYesNo Or vbDefaultButton2, EditableTitle) <> vbYes Then GoTo CleanUp
        End If
        For index = 1 To layers.Count
            Set ownLayer = layers(index)
            MoveArtwork ownLayer, x, y
            size = sizes(index)
            If layout = 0 Then x = x + size(0) + gap
            If layout = 1 Then y = y - size(1) - gap
        Next index
    End If
    doc.EndCommandGroup
    openGroup = False
    Exit Sub

Failed:
    failure = Err.Description
CleanUp:
    On Error Resume Next
    If openGroup Then
        If layout = 2 Then
            For index = doc.Pages.Count To priorPageCount + 1 Step -1
                Err.Clear
                doc.Pages(index).Delete
                If Err.Number <> 0 Then cleanupFailed = True
            Next index
        Else
            For Each ownLayer In layers
                Err.Clear
                ownLayer.Delete
                If Err.Number <> 0 Then cleanupFailed = True
            Next ownLayer
        End If
        originalPage.Activate
        doc.ClearSelection
        If Not originalSelection Is Nothing Then originalSelection.CreateSelection
        Err.Clear
        doc.EndCommandGroup
        If Err.Number <> 0 Then cleanupFailed = True
    End If
    On Error GoTo 0
    If cleanupFailed Then failure = failure & vbCrLf & _
        "O CorelDRAW não confirmou a remoção de todas as alterações. Verifique o documento e use Ctrl+Z se necessário."
    If Len(failure) > 0 Then Err.Raise vbObjectError + 1210, , failure
End Sub

Private Sub ImportEditableDocuments(ByVal rows As Collection, ByVal originalDoc As Document)
    Dim opened As New Collection, doc As Document, target As Page, ownLayer As Layer
    Dim fields As Variant, width As Double, height As Double, failure As String

    On Error GoTo Failed
    For Each fields In rows
        Set doc = Application.CreateDocument()
        opened.Add doc
        width = doc.ToUnits(fields(1), cdrInch)
        height = doc.ToUnits(fields(2), cdrInch)
        Set target = doc.ActivePage
        target.SetSize width, height
        If Not PageSizeMatches(doc, target, width, height) Then
            Err.Raise vbObjectError + 1205, , "O CorelDRAW não aceitou as dimensões da nova página."
        End If
        Set ownLayer = CreateImportLayer(target, "PDF importado")
        doc.BeginCommandGroup EditableTitle
        ImportEditableLayer doc, ownLayer, CStr(fields(0))
        MoveArtwork ownLayer, target.LeftX, target.TopY
        doc.EndCommandGroup
    Next fields
    Exit Sub

Failed:
    failure = Err.Description
    On Error Resume Next
    doc.EndCommandGroup
    For Each doc In opened
        doc.Dirty = False
        doc.Close
    Next doc
    If Not originalDoc Is Nothing Then originalDoc.Activate
    On Error GoTo 0
    Err.Raise vbObjectError + 1210, , failure
End Sub

Private Sub ImportEditableLayer(ByVal doc As Document, ByVal target As Layer, ByVal path As String)
    Dim options As New StructImportOptions, item As Shape
    options.Mode = cdrImportFull
    options.LinkBitmapExternally = False
    options.UseOPILinks = False
    doc.ClearSelection
    target.Activate
    target.Import path, cdrPDF, options
    For Each item In doc.SelectionRange
        If item.Layer.Name <> target.Name Then
            Err.Raise vbObjectError + 1219, , "O filtro PDF colocou objetos fora da camada de destino."
        End If
    Next item
End Sub

Private Sub MoveArtwork(ByVal target As Layer, ByVal x As Double, ByVal y As Double)
    Dim objects As ShapeRange, left As Double, bottom As Double, width As Double, height As Double
    Set objects = target.Shapes.All
    If objects.Count = 0 Then Exit Sub
    objects.GetBoundingBox left, bottom, width, height, True
    objects.Move x - left, y - (bottom + height)
End Sub

Private Function PageSizeMatches(ByVal doc As Document, ByVal target As Page, ByVal width As Double, _
    ByVal height As Double) As Boolean
    Dim tolerance As Double
    tolerance = doc.ToUnits(0.1, cdrMillimeter)
    PageSizeMatches = Abs(target.SizeWidth - width) <= tolerance And Abs(target.SizeHeight - height) <= tolerance
End Function

Private Function CreateImportLayer(ByVal target As Page, Optional ByVal baseName As String = "TIFF importado") As Layer
    Dim layer As Layer, candidate As String, suffix As Long, occupied As Boolean
    candidate = baseName
    Do
        occupied = False
        For Each layer In target.AllLayers
            If StrComp(layer.Name, candidate, vbTextCompare) = 0 Then
                occupied = True
                Exit For
            End If
        Next layer
        If Not occupied Then Exit Do
        suffix = suffix + 1
        candidate = baseName & " " & CStr(suffix + 1)
    Loop
    Set CreateImportLayer = target.CreateLayer(candidate)
End Function

Private Sub FindClearPosition(ByVal target As Page, ByVal layout As Long, ByVal width As Double, _
    ByVal height As Double, ByVal gap As Double, ByRef x As Double, ByRef y As Double, _
    Optional ByVal ignoredLayers As Object = Nothing)
    Dim layer As Layer, collision As Boolean, rightmost As Double, lowest As Double
    rightmost = x
    lowest = y
    For Each layer In target.AllLayers
        If ignoredLayers Is Nothing Then
            CheckLayer layer, x, y, width, height, gap, collision, rightmost, lowest
        ElseIf Not ignoredLayers.Exists(layer.Name) Then
            CheckLayer layer, x, y, width, height, gap, collision, rightmost, lowest
        End If
    Next layer
    CheckLayer target.DesktopLayer, x, y, width, height, gap, collision, rightmost, lowest
    If Not collision Then Exit Sub

    Select Case layout
        Case 0: x = rightmost + gap
        Case 1: y = lowest - gap
        Case 2
            Err.Raise vbObjectError + 1211, , "A nova página tem objetos de uma camada principal ou da área de trabalho " & _
                "sobre a zona de colocação. Escolha outra disposição ou outro documento."
    End Select
End Sub

Private Sub CheckLayer(ByVal layer As Layer, ByVal x As Double, ByVal y As Double, ByVal width As Double, _
    ByVal height As Double, ByVal gap As Double, ByRef collision As Boolean, ByRef rightmost As Double, _
    ByRef lowest As Double)
    Dim item As Shape, left As Double, bottom As Double, itemWidth As Double, itemHeight As Double
    If layer Is Nothing Then Exit Sub
    For Each item In layer.Shapes
        If item.Type <> cdrGuidelineShape Then
            item.GetBoundingBox left, bottom, itemWidth, itemHeight, True
            If left + itemWidth > rightmost Then rightmost = left + itemWidth
            If bottom < lowest Then lowest = bottom
            If left + itemWidth + gap > x And left - gap < x + width And _
                bottom + itemHeight + gap > y - height And bottom - gap < y Then collision = True
        End If
    Next item
End Sub

Private Function RunHelper(ByVal helper As String, ByVal taskId As String, ByVal owner As LongPtr, ByVal mode As String) As Long
    Const WaitCompleted As Long = 0
    Const WaitTimedOut As Long = 258
    Dim child As ChildProcess
#If Win64 Then
    Dim startup(0 To 103) As Byte
#Else
    Dim startup(0 To 67) As Byte
#End If
    Dim commandLine As String, failure As String
    Dim waitResult As Long, exitCode As Long, restoreOwner As Boolean

    On Error GoTo Failed
    ' Only cb is set in STARTUPINFOW. The rest of the zeroed buffer selects defaults.
    startup(0) = UBound(startup) + 1
    commandLine = """" & helper & """ " & taskId & " " & CStr(owner)
    If Len(mode) > 0 Then commandLine = commandLine & " " & mode
    commandLine = commandLine & vbNullChar
    restoreOwner = (IsWindowEnabled(owner) <> 0)
    If restoreOwner Then EnableWindow owner, 0
    If CreateProcessW(StrPtr(helper), StrPtr(commandLine), 0, 0, 0, 0, 0, 0, startup(0), child) = 0 Then
        Err.Raise vbObjectError + 1216, , "Não foi possível iniciar o auxiliar de importação. Repare a instalação."
    End If

    Do
        waitResult = WaitForSingleObject(child.Process, 40)
        If waitResult <> WaitTimedOut Then Exit Do
        ' Keep Windows messages flowing while the child owns the dialogs.
        DoEvents
    Loop
    If waitResult <> WaitCompleted Or GetExitCodeProcess(child.Process, exitCode) = 0 Then
        Err.Raise vbObjectError + 1217, , "Não foi possível confirmar o resultado do auxiliar de importação."
    End If
    RunHelper = exitCode
    GoTo CleanUp

Failed:
    failure = Err.Description
CleanUp:
    On Error Resume Next
    If child.Thread <> 0 Then CloseHandle child.Thread
    If child.Process <> 0 Then CloseHandle child.Process
    If restoreOwner Then
        EnableWindow owner, 1
        SetForegroundWindow owner
    End If
    On Error GoTo 0
    If Len(failure) > 0 Then Err.Raise vbObjectError + 1218, , failure
End Function

Private Function NewGuid() As String
    Dim value As GuidValue, buffer As String
    buffer = String$(39, vbNullChar)
    If CoCreateGuid(value) <> 0 Or StringFromGUID2(value, StrPtr(buffer), Len(buffer)) <> 39 Then
        Err.Raise vbObjectError + 1212, , "Não foi possível criar um identificador temporário."
    End If
    NewGuid = LCase$(Replace$(Mid$(buffer, 2, 36), "-", ""))
End Function

Private Function GetHelperPath(ByVal runner As Object) As String
    On Error Resume Next
    GetHelperPath = CStr(runner.RegRead(HelperKey))
End Function

Private Sub InvalidManifest()
    Err.Raise vbObjectError + 1213, , "A lista de páginas preparada para importação é inválida."
End Sub
