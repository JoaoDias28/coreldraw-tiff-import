using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ImportarTiff
{
    internal sealed class PagePicker : Form
    {
        private const int BatchSize = 12;
        private readonly Artwork artwork;
        private readonly HashSet<int> selected = new HashSet<int>();
        private readonly Dictionary<int, string> cache = new Dictionary<int, string>();
        private readonly FlowLayoutPanel thumbnails = new FlowLayoutPanel();
        private readonly Label summary = new Label();
        private readonly ComboBox layout = new ComboBox();
        private readonly ComboBox textMode = new ComboBox();
        private readonly TextBox ranges = new TextBox { Width = 105 };
        private readonly Button import = new Button { Text = "Importar", AutoSize = true };
        private readonly Button previous = new Button { Text = "Anterior", AutoSize = true };
        private readonly Button next = new Button { Text = "Seguinte", AutoSize = true };
        private readonly CancellationTokenSource cancellation = new CancellationTokenSource();
        private int batch;
        private bool loading;
        private bool updating;
        private bool closePending;
        private bool previewsFailed;
        private readonly bool hasDestination;

        public SourcePage[] Pages => artwork.Pages.Where(page => selected.Contains(page.Number)).ToArray();
        public int LayoutMode => hasDestination ? layout.SelectedIndex : 3;
        public bool TextAsCurves => textMode.SelectedIndex == 1;

        public PagePicker(Artwork artwork, bool editable, bool hasDestination)
        {
            this.artwork = artwork;
            this.hasDestination = hasDestination;
            Text = editable ? Program.EditableTitle : Program.Title;
            ClientSize = new Size(690, 555);
            MinimumSize = new Size(630, 460);
            AutoScaleMode = AutoScaleMode.Dpi;
            StartPosition = FormStartPosition.CenterParent;
            ShowInTaskbar = false;
            MaximizeBox = false;
            MinimizeBox = false;

            var rows = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(12), ColumnCount = 1, RowCount = 5 };
            rows.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            rows.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            rows.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            rows.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            rows.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            Controls.Add(rows);
            if (editable)
            {
                var textOptions = CreateRow();
                var textLabel = new Label { Text = "Importar texto como", AutoSize = true, Margin = new Padding(3, 7, 3, 0) };
                textMode.DropDownStyle = ComboBoxStyle.DropDownList;
                textMode.Width = 155;
                textMode.AccessibleName = textLabel.Text;
                textMode.Items.AddRange(new object[] { "Texto", "Curvas" });
                textMode.SelectedIndex = 0;
                textOptions.Controls.AddRange(new Control[] { textLabel, textMode });
                rows.Controls.Add(textOptions, 0, 0);
                if (artwork.Pages.Length == 1) selected.Add(artwork.Pages[0].Number);
            }
            else
            {
                rows.Controls.Add(new Label { AutoSize = true, Text = Program.RasterWarning, Dock = DockStyle.Fill,
                    MaximumSize = new Size(640, 0), Margin = new Padding(0, 0, 0, 8) }, 0, 0);
            }

            thumbnails.Dock = DockStyle.Fill;
            thumbnails.AutoScroll = true;
            thumbnails.BorderStyle = BorderStyle.FixedSingle;
            rows.Controls.Add(thumbnails, 0, 1);

            var navigation = CreateRow();
            summary.AutoSize = true;
            summary.Margin = new Padding(10, 7, 0, 0);
            navigation.Controls.AddRange(new Control[] { previous, next, summary });
            rows.Controls.Add(navigation, 0, 2);

            var selection = CreateRow();
            var selectAll = new Button { Text = "Selecionar tudo", AutoSize = true };
            var clear = new Button { Text = "Limpar seleção", AutoSize = true };
            var apply = new Button { Text = "Aplicar", AutoSize = true };
            var rangeLabel = new Label { Text = "Intervalos (1-3, 5)", AutoSize = true, Margin = new Padding(8, 7, 0, 0) };
            ranges.AccessibleName = rangeLabel.Text;
            selection.Controls.AddRange(new Control[] { selectAll, clear, rangeLabel, ranges, apply });
            rows.Controls.Add(selection, 0, 3);

            var actions = CreateRow();
            var layoutLabel = new Label { Text = "Disposição", AutoSize = true, Margin = new Padding(3, 7, 3, 0) };
            layout.DropDownStyle = ComboBoxStyle.DropDownList;
            layout.Width = 282;
            layout.AccessibleName = layoutLabel.Text;
            if (hasDestination)
                layout.Items.AddRange(new object[] { "Lado a lado na página atual", "Na vertical na página atual",
                    editable ? "Páginas separadas neste documento" : "Uma nova página por imagem" });
            if (editable) layout.Items.Add("Um novo documento por página");
            layout.SelectedIndex = 0;
            var cancel = new Button { Text = "Cancelar", AutoSize = true, DialogResult = DialogResult.Cancel };
            actions.Controls.AddRange(new Control[] { layoutLabel, layout, import, cancel });
            rows.Controls.Add(actions, 0, 4);
            AcceptButton = import;
            CancelButton = cancel;
            import.Click += (_, __) =>
            {
                if (selected.Count > 0 && !loading) DialogResult = DialogResult.OK;
            };

            previous.Click += async (_, __) => await ShowBatch(batch - 1);
            next.Click += async (_, __) => await ShowBatch(batch + 1);
            selectAll.Click += (_, __) => UpdateSelection(Enumerable.Range(1, artwork.Pages.Length));
            clear.Click += (_, __) => { ranges.Clear(); UpdateSelection(Enumerable.Empty<int>()); };
            apply.Click += (_, __) => ApplyRanges();
            ranges.KeyDown += (_, e) =>
            {
                if (e.KeyCode != Keys.Enter) return;
                e.SuppressKeyPress = true;
                ApplyRanges();
            };
            Shown += async (_, __) => await ShowBatch(0);
            FormClosing += (_, e) =>
            {
                if (!loading) return;
                e.Cancel = true;
                closePending = true;
                cancellation.Cancel();
            };
            UpdateStatus();
        }

        private static FlowLayoutPanel CreateRow()
        {
            return new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false, Margin = new Padding(0, 4, 0, 0) };
        }

        private async Task ShowBatch(int index)
        {
            if (loading) return;
            batch = index;
            SourcePage[] pages = artwork.Pages.Skip(index * BatchSize).Take(BatchSize).ToArray();
            loading = true;
            previewsFailed = false;
            UpdateStatus();
            try
            {
                if (!cache.ContainsKey(pages[0].Number))
                {
                    string[] paths = await Task.Run(() => artwork.Thumbnails(pages, cancellation.Token));
                    for (int i = 0; i < pages.Length; i++) cache[pages[i].Number] = paths[i];
                }
            }
            catch (OperationCanceledException) when (closePending) { }
            catch (Exception exception)
            {
                if (!closePending)
                {
                    previewsFailed = true;
                    MessageBox.Show(this, "Não foi possível gerar as miniaturas.\n\n" + Program.ErrorMessage(exception),
                        Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                }
            }
            finally
            {
                loading = false;
            }

            if (closePending)
            {
                DialogResult = DialogResult.Cancel;
                Close();
                return;
            }

            ClearThumbnails();
            foreach (SourcePage page in pages) AddThumbnail(page);
            UpdateStatus();
        }

        private void AddThumbnail(SourcePage page)
        {
            var item = new Panel { Width = 146, Height = 144, Margin = new Padding(4) };
            var picture = new PictureBox { Dock = DockStyle.Top, Height = 110, SizeMode = PictureBoxSizeMode.Zoom,
                BackColor = SystemColors.Window, Cursor = Cursors.Hand };
            if (cache.TryGetValue(page.Number, out string path))
            {
                try
                {
                    using (var image = Image.FromFile(path)) picture.Image = new Bitmap(image);
                }
                catch (Exception exception) when (exception is System.IO.IOException || exception is ArgumentException ||
                    exception is OutOfMemoryException || exception is System.Runtime.InteropServices.ExternalException)
                {
                    previewsFailed = true;
                }
            }
            var check = new CheckBox { Text = "Página " + page.Number, Dock = DockStyle.Bottom,
                Checked = selected.Contains(page.Number), Tag = page.Number, Height = 27 };
            check.CheckedChanged += (_, __) =>
            {
                if (updating) return;
                if (check.Checked) selected.Add(page.Number);
                else selected.Remove(page.Number);
                UpdateStatus();
            };
            picture.Click += (_, __) => check.Checked = !check.Checked;
            item.Controls.AddRange(new Control[] { picture, check });
            thumbnails.Controls.Add(item);
        }

        private void ApplyRanges()
        {
            var numbers = new HashSet<int>();
            foreach (string range in ranges.Text.Split(','))
            {
                string[] edges = range.Split('-');
                int end = 0;
                if (edges.Length > 2 || !Int32.TryParse(edges[0], out int start) ||
                    (edges.Length == 2 && !Int32.TryParse(edges[1], out end)))
                {
                    ShowRangeError();
                    return;
                }
                if (edges.Length == 1) end = start;
                if (start < 1 || end < start || end > artwork.Pages.Length)
                {
                    ShowRangeError();
                    return;
                }
                numbers.UnionWith(Enumerable.Range(start, end - start + 1));
            }
            UpdateSelection(numbers);
        }

        private void ShowRangeError()
        {
            MessageBox.Show(this, "Introduza páginas ou intervalos separados por vírgulas, até à página " +
                artwork.Pages.Length + ".", Text, MessageBoxButtons.OK, MessageBoxIcon.Information);
        }

        private void UpdateSelection(IEnumerable<int> pages)
        {
            selected.Clear();
            selected.UnionWith(pages);
            updating = true;
            foreach (Control panel in thumbnails.Controls)
                foreach (CheckBox check in panel.Controls.OfType<CheckBox>())
                    check.Checked = selected.Contains((int)check.Tag);
            updating = false;
            UpdateStatus();
        }

        private void UpdateStatus()
        {
            previous.Enabled = !loading && batch > 0;
            next.Enabled = !loading && (batch + 1) * BatchSize < artwork.Pages.Length;
            import.Enabled = !loading && selected.Count > 0;
            summary.Text = loading ? "A gerar miniaturas…" :
                String.Format("{0}–{1} de {2} páginas. {3} selecionadas.{4}", batch * BatchSize + 1,
                    Math.Min((batch + 1) * BatchSize, artwork.Pages.Length), artwork.Pages.Length, selected.Count,
                    previewsFailed ? " Sem miniaturas." : "");
        }

        private void ClearThumbnails()
        {
            Control[] controls = thumbnails.Controls.Cast<Control>().ToArray();
            foreach (Control panel in controls)
            {
                foreach (PictureBox picture in panel.Controls.OfType<PictureBox>()) picture.Image?.Dispose();
                panel.Dispose();
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                ClearThumbnails();
                cancellation.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
