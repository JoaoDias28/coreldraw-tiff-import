using System;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

namespace ImportarTiff
{
    internal static class Program
    {
        internal const string Title = "Importar como TIFF...";
        internal const string EditableTitle = "Importar PDF editável...";
        internal const string RasterWarning =
            "O TIFF converte cores diretas em CMYK, achata transparências e transforma os contornos de corte em pixéis. " +
            "Se precisar dessas propriedades para produção, mantenha o ficheiro original.";

        [STAThread]
        private static int Main(string[] args)
        {
            if (args.Length < 2 || args.Length > 3 || !Guid.TryParseExact(args[0], "N", out Guid id) ||
                !Int64.TryParse(args[1], NumberStyles.Integer, CultureInfo.InvariantCulture, out long handle))
                return 2;
            string mode = args.Length == 3 ? args[2] : "tiff";
            bool editable = mode == "editable" || mode == "editable-new";
            if (!editable && mode != "tiff") return 2;

            var owner = new WindowOwner(new IntPtr(handle));
            string title = editable ? EditableTitle : Title;
            string job = Path.Combine(Path.GetTempPath(), "ImportarTIFF-" + id.ToString("N"));
            if (!Directory.Exists(job)) return 2;

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            try
            {
                return Import(owner, job, editable, mode != "editable-new", title);
            }
            catch (OperationCanceledException) { return 1; }
            catch (Exception exception)
            {
                MessageBox.Show(owner, ErrorMessage(exception), title, MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 3;
            }
        }

        private static int Import(IWin32Window owner, string job, bool editable, bool hasDestination, string title)
        {
            string source;
            using (var dialog = new OpenFileDialog
            {
                Title = title,
                Filter = editable ? "PDF e Illustrator compatível (*.pdf;*.ai)|*.pdf;*.ai"
                    : "Arte para impressão (*.pdf;*.ai;*.eps;*.ps)|*.pdf;*.ai;*.eps;*.ps|Todos os ficheiros (*.*)|*.*",
                CheckFileExists = true,
                RestoreDirectory = true,
                Multiselect = false
            })
            {
                if (dialog.ShowDialog(owner) != DialogResult.OK) return 1;
                source = dialog.FileName;
            }

            string ghostscript = FindGhostscript();
            RenderSettings settings = editable ? new RenderSettings() : ReadSettings();
            using (Artwork artwork = RunWithProgress(owner, title, "A analisar o ficheiro…",
                token => new Artwork(ghostscript, job, source, settings, token)))
            {
                SourcePage[] pages = artwork.Pages;
                int layout = 0;
                bool textAsCurves = false;
                if (editable || pages.Length > 1)
                {
                    using (var picker = new PagePicker(artwork, editable, hasDestination))
                    {
                        if (picker.ShowDialog(owner) != DialogResult.OK) return 1;
                        pages = picker.Pages;
                        layout = picker.LayoutMode;
                        textAsCurves = picker.TextAsCurves;
                    }
                }

                if (editable)
                {
                    OutputPage[] result = RunWithProgress(owner, title, "A preparar as páginas selecionadas…",
                        token => artwork.PrepareEditable(pages, textAsCurves, token));
                    WriteResult(job, layout, 0, result);
                    return 0;
                }

                long disk = artwork.EstimateDisk(pages);
                double memory = artwork.EstimateRasterMemory(pages);
                if (memory >= 2d * 1024 * 1024 * 1024)
                {
                    string estimate = String.Format(CultureInfo.GetCultureInfo("pt-PT"),
                        "O formato é grande. O TIFF pode ocupar até {0:N1} GB no disco temporário. " +
                        "A maior página corresponde a {1:N1} GB rasterizada antes do processamento em bandas. Continuar?",
                        disk / 1073741824d, memory / 1073741824d);
                    if (MessageBox.Show(owner, estimate, Title, MessageBoxButtons.YesNo,
                        MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return 1;
                }

                OutputPage[] tiffs = RunWithProgress(owner, title, "A converter as páginas selecionadas…",
                    token => artwork.Render(pages, token));
                if (artwork.Pages.Length == 1 && MessageBox.Show(owner, RasterWarning + "\n\nImportar o TIFF?",
                    Title, MessageBoxButtons.YesNo, MessageBoxIcon.Warning,
                    MessageBoxDefaultButton.Button2) != DialogResult.Yes) return 1;

                WriteResult(job, layout, settings.Dpi, tiffs);
            }
            return 0;
        }

        private static void WriteResult(string job, int layout, int dpi, OutputPage[] result)
        {
            var lines = result.Select(page => String.Join("\t", Path.GetFileName(page.Path),
                page.Source.WidthPt.ToString("R", CultureInfo.InvariantCulture),
                page.Source.HeightPt.ToString("R", CultureInfo.InvariantCulture)));
            File.WriteAllLines(Path.Combine(job, "resultado.txt"),
                new[] { layout.ToString(CultureInfo.InvariantCulture) + "\t" + dpi.ToString(CultureInfo.InvariantCulture) }
                    .Concat(lines), Encoding.Unicode);
        }

        private static RenderSettings ReadSettings()
        {
            var settings = new RenderSettings();
            string path = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "render.conf");
            if (!File.Exists(path)) return settings;
            foreach (string line in File.ReadLines(path))
            {
                if (String.IsNullOrWhiteSpace(line) || line.TrimStart().StartsWith("#", StringComparison.Ordinal)) continue;
                string[] parts = line.Split(new[] { '=' }, 2);
                if (parts.Length != 2) throw new InvalidDataException("A configuração interna de renderização é inválida.");
                string value = parts[1].Trim();
                switch (parts[0].Trim())
                {
                    case "dpi" when Int32.TryParse(value, out int dpi) && dpi >= 72 && dpi <= 1200:
                        settings.Dpi = dpi;
                        break;
                    case "supersample" when Int32.TryParse(value, out int scale) && scale >= 1 && scale <= 4:
                        settings.Supersample = scale;
                        break;
                    case "threads" when Int32.TryParse(value, out int threads) && threads >= 1 && threads <= 8:
                        settings.Threads = threads;
                        break;
                    case "compression" when value == "lzw" || value == "none":
                        settings.Compression = value;
                        break;
                    case "output-profile":
                        if (value.Length > 0) settings.OutputProfile = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, value);
                        break;
                    default:
                        throw new InvalidDataException("A configuração interna de renderização é inválida.");
                }
            }
            return settings;
        }

        private static string FindGhostscript()
        {
            var views = Environment.Is64BitOperatingSystem
                ? new[] { RegistryView.Registry64, RegistryView.Registry32 }
                : new[] { RegistryView.Registry32 };
            var minimum = new Version(10, 8);
            Version newest = minimum;
            string result = null;
            foreach (RegistryView view in views)
            {
                using (RegistryKey machine = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, view))
                using (RegistryKey installed = machine.OpenSubKey(@"SOFTWARE\GPL Ghostscript"))
                {
                    if (installed == null) continue;
                    foreach (string key in installed.GetSubKeyNames())
                    {
                        if (!Version.TryParse(key, out Version version) || version < newest) continue;
                        using (RegistryKey release = installed.OpenSubKey(key))
                        {
                            string library = release?.GetValue("GS_DLL") as string;
                            if (String.IsNullOrEmpty(library) || !Path.IsPathRooted(library) || !File.Exists(library)) continue;
                            string name;
                            switch (Path.GetFileName(library).ToLowerInvariant())
                            {
                                case "gsdll64.dll": name = "gswin64c.exe"; break;
                                case "gsdll32.dll": name = "gswin32c.exe"; break;
                                default: continue;
                            }
                            string candidate = Path.Combine(Path.GetDirectoryName(library), name);
                            if (File.Exists(candidate) && (result == null || version > newest))
                            {
                                newest = version;
                                result = candidate;
                            }
                        }
                    }
                }
            }
            return result ?? throw new InvalidOperationException(
                "Não foi encontrado um Ghostscript compatível. Execute novamente o instalador de Importar como TIFF.");
        }

        internal static string ErrorMessage(Exception exception)
        {
            if (exception is InvalidDataException || exception is TimeoutException ||
                exception is ArgumentException || exception is InvalidOperationException)
                return exception.Message;
            return "Não foi possível converter o ficheiro. Verifique as permissões e o espaço em disco.\n\n" + exception.Message;
        }

        private static T RunWithProgress<T>(IWin32Window owner, string title, string text, Func<CancellationToken, T> operation)
        {
            using (var cancellation = new CancellationTokenSource())
            using (var window = new Form
            {
                Text = title, ClientSize = new System.Drawing.Size(430, 118),
                FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false,
                StartPosition = FormStartPosition.CenterParent, ShowInTaskbar = false, AutoScaleMode = AutoScaleMode.Dpi
            })
            {
                var status = new Label { Text = text, AutoSize = true, Left = 14, Top = 13 };
                var bar = new ProgressBar { Style = ProgressBarStyle.Marquee, Left = 14, Top = 40, Width = 402 };
                var cancel = new Button { Text = "Cancelar", Left = 326, Top = 76, Width = 90 };
                window.Controls.AddRange(new Control[] { status, bar, cancel });
                window.CancelButton = cancel;
                cancel.DialogResult = DialogResult.None;
                bool finished = false;
                T result = default(T);
                Exception failure = null;
                Action requestCancel = () =>
                {
                    cancel.Enabled = false;
                    status.Text = "A cancelar…";
                    cancellation.Cancel();
                };
                cancel.Click += (_, __) => requestCancel();
                window.FormClosing += (_, e) =>
                {
                    if (finished) return;
                    e.Cancel = true;
                    requestCancel();
                };
                window.Shown += async (_, __) =>
                {
                    try { result = await Task.Run(() => operation(cancellation.Token)); }
                    catch (Exception exception) { failure = exception; }
                    finished = true;
                    window.Close();
                };
                window.ShowDialog(owner);
                if (failure != null) System.Runtime.ExceptionServices.ExceptionDispatchInfo.Capture(failure).Throw();
                if (cancellation.IsCancellationRequested)
                {
                    if (result is IDisposable disposable) disposable.Dispose();
                    cancellation.Token.ThrowIfCancellationRequested();
                }
                return result;
            }
        }

        private sealed class WindowOwner : IWin32Window
        {
            public WindowOwner(IntPtr handle) { Handle = handle; }
            public IntPtr Handle { get; }
        }
    }
}
