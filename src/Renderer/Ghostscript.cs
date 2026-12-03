using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace ImportarTiff
{
    internal sealed class RenderSettings
    {
        public int Dpi = 300;
        public int Supersample = 2;
        public int Threads = 2;
        public string Compression = "lzw";
        public string OutputProfile = null;
    }

    internal sealed class SourcePage
    {
        public int Number;
        public double WidthPt;
        public double HeightPt;
    }

    internal sealed class OutputPage
    {
        public SourcePage Source;
        public string Path;
    }

    internal sealed class Artwork : IDisposable
    {
        private const string Pdf = "artwork.pdf";
        private static readonly CultureInfo Invariant = CultureInfo.InvariantCulture;
        // Ghostscript's PDF compatibility operators load the inherited page dictionary.
        private const string InspectCode = @"
(artwork.pdf) (r) file runpdfbegin
(TIFFCOUNT ) print pdfpagecount =
1 1 pdfpagecount {
  /n exch def n pdfgetpage /p exch def
  (TIFFPAGE ) print n =only ( ) print
  p /MediaBox get aload pop
  4 array astore { =only ( ) print } forall
  p /CropBox known {p /CropBox get} {p /MediaBox get} ifelse
  aload pop 4 array astore { =only ( ) print } forall
  p /Rotate known {p /Rotate get} {0} ifelse =only ( ) print
  p /UserUnit known {p /UserUnit get} {1} ifelse =
} for runpdfend quit";

        private static readonly Regex FontWarning = new Regex(
            @"substitut.{0,80}font|font.{0,80}substitut|can't find.{0,60}font|cannot find.{0,60}font|could(?: not|n't) find.{0,60}font|missing.{0,30}font|font.{0,30}not found|Glyph.*not found|.notdef",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

        private readonly string executable;
        private readonly string folder;
        private readonly RenderSettings settings;
        private readonly string profileOption;
        public SourcePage[] Pages { get; }

        public Artwork(string executable, string folder, string source, RenderSettings settings, CancellationToken token)
        {
            this.executable = executable;
            this.folder = folder;
            this.settings = settings;
            try
            {
                if (!String.IsNullOrEmpty(settings.OutputProfile))
                {
                    File.Copy(settings.OutputProfile, Path.Combine(folder, "output.icc"));
                    profileOption = "-sOutputICCProfile=output.icc";
                }

                CheckSpace(new FileInfo(source).Length + 16 * 1024 * 1024L);
                // Keep untrusted path text out of Ghostscript option and PostScript parsing.
                string staged = Path.Combine(folder, "original.bin");
                File.Copy(source, staged);
                switch (Detect(staged))
                {
                    case "pdf":
                        File.Move(staged, Path.Combine(folder, Pdf));
                        break;
                    case "eps":
                        Normalize("-dEPSCrop", token);
                        break;
                    case "ps":
                        Normalize(null, token);
                        break;
                    default:
                        throw new InvalidDataException("Formato não reconhecido. Escolha um PDF, um AI compatível com PDF ou um ficheiro PostScript/EPS.");
                }

                string geometry = Run(token, "-dNODISPLAY", "-dPDFSTOPONERROR",
                    "--permit-file-read=" + Pdf, "-c", InspectCode);
                Pages = ParseGeometry(geometry);
            }
            catch
            {
                Dispose();
                throw;
            }
        }

        private static string Detect(string path)
        {
            byte[] header = new byte[1024];
            int count;
            using (var stream = File.OpenRead(path)) count = stream.Read(header, 0, header.Length);
            if (count >= 4 && header[0] == 0xc5 && header[1] == 0xd0 && header[2] == 0xd3 && header[3] == 0xc6)
                return "eps";
            string text = Encoding.ASCII.GetString(header, 0, count).TrimStart('\r', '\n', ' ', '\t');
            if (text.StartsWith("%!PS", StringComparison.Ordinal))
                return Regex.IsMatch(text, @"^%!PS[^\r\n]*EPSF", RegexOptions.CultureInvariant) ? "eps" : "ps";
            return Regex.IsMatch(text, @"%PDF-[0-9]\.[0-9]", RegexOptions.CultureInvariant) ? "pdf" : "";
        }

        private void Normalize(string epsCrop, CancellationToken token)
        {
            Run(token, "-sDEVICE=pdfwrite", "-dAutoRotatePages=/None", "-dEmbedAllFonts=true",
                "-dDownsampleColorImages=false", "-dDownsampleGrayImages=false", "-dDownsampleMonoImages=false",
                epsCrop, "-sOutputFile=" + Pdf, "-f", "original.bin");
            File.Delete(Path.Combine(folder, "original.bin"));
        }

        internal static SourcePage[] ParseGeometry(string output)
        {
            var countMatch = Regex.Match(output, @"(?m)^TIFFCOUNT (\d+)\s*$");
            if (!countMatch.Success || !Int32.TryParse(countMatch.Groups[1].Value, out int count) || count < 1)
                throw new InvalidDataException("Não foi possível determinar as páginas do ficheiro.");

            var lines = Regex.Matches(output, @"(?m)^TIFFPAGE ([^\r\n]+)");
            if (lines.Count != count)
                throw new InvalidDataException("Não foi possível ler as dimensões de todas as páginas.");

            var pages = new List<SourcePage>(count);
            foreach (Match line in lines)
            {
                string[] fields = line.Groups[1].Value.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
                if (fields.Length != 11 || !Int32.TryParse(fields[0], out int number) || number != pages.Count + 1)
                    throw new InvalidDataException("A numeração das páginas é inválida.");

                double[] values = fields.Skip(1).Select(value => Double.Parse(value, NumberStyles.Float, Invariant)).ToArray();
                double width = (Math.Min(values[2], values[6]) - Math.Max(values[0], values[4])) * values[9];
                double height = (Math.Min(values[3], values[7]) - Math.Max(values[1], values[5])) * values[9];
                if (values[8] % 180 != 0)
                {
                    double originalWidth = width;
                    width = height;
                    height = originalWidth;
                }

                if (values.Any(value => Double.IsNaN(value) || Double.IsInfinity(value)) ||
                    values[8] % 90 != 0 || values[9] <= 0 ||
                    Double.IsInfinity(width) || Double.IsInfinity(height) || width <= 0 || height <= 0)
                    throw new InvalidDataException("O ficheiro contém uma página com dimensões inválidas.");

                pages.Add(new SourcePage { Number = number, WidthPt = width, HeightPt = height });
            }

            return pages.ToArray();
        }

        public string[] Thumbnails(IEnumerable<SourcePage> pages, CancellationToken token)
        {
            string batch = "preview-" + Guid.NewGuid().ToString("N");
            SourcePage[] selection = pages.ToArray();
            Run(token, "-dPDFSTOPONERROR", "-dUseCropBox", "-dPDFFitPage", "-dFIXEDMEDIA",
                "-r36", "-g144x144", "-sDEVICE=png16m", "-dTextAlphaBits=4", "-dGraphicsAlphaBits=4",
                "-sPageList=" + PageList(selection), "-sOutputFile=" + batch + "-%04d.png", "-f", Pdf);
            return Enumerable.Range(1, selection.Length)
                .Select(index => Path.Combine(folder, batch + "-" + index.ToString("D4", Invariant) + ".png"))
                .ToArray();
        }

        public long EstimateDisk(IEnumerable<SourcePage> pages)
        {
            double total = 32 * 1024 * 1024L;
            foreach (SourcePage page in pages)
            {
                double bytes = PixelCount(page) * 4;
                // Keep each classic TIFF well within its 32-bit file offset limit.
                if (bytes >= 3_900_000_000d)
                    throw new InvalidDataException("A página " + page.Number + " excede o limite de um TIFF clássico a " + settings.Dpi + " ppp.");
                total += bytes * 1.25 + 2 * 1024 * 1024;
            }

            if (total >= Int64.MaxValue)
                throw new InvalidDataException("A seleção é demasiado grande para o espaço de trabalho.");
            return (long)Math.Ceiling(total);
        }

        public double EstimateRasterMemory(IEnumerable<SourcePage> pages)
        {
            return pages.Max(page => PixelCount(page) * 4d * settings.Supersample * settings.Supersample);
        }

        private double PixelCount(SourcePage page)
        {
            return Math.Ceiling(page.WidthPt * settings.Dpi / 72) * Math.Ceiling(page.HeightPt * settings.Dpi / 72);
        }

        public OutputPage[] Render(IEnumerable<SourcePage> pages, CancellationToken token)
        {
            SourcePage[] selection = pages.OrderBy(page => page.Number).ToArray();
            if (selection.Length == 0 || selection.Select(page => page.Number).Distinct().Count() != selection.Length)
                throw new ArgumentException("Selecione pelo menos uma página, sem duplicados.");

            CheckSpace(EstimateDisk(selection));
            var files = new List<string>();
            // Keep the command line short even for very sparse selections on Windows.
            for (int offset = 0; offset < selection.Length; offset += 400)
            {
                SourcePage[] batch = selection.Skip(offset).Take(400).ToArray();
                string prefix = "tiff-" + offset.ToString(Invariant) + "-";
                Run(token, "-dPDFSTOPONERROR", "-dUseCropBox", "-sDEVICE=tiffscaled32",
                    "-r" + (settings.Dpi * settings.Supersample).ToString(Invariant),
                    "-dDownScaleFactor=" + settings.Supersample.ToString(Invariant),
                    "-dNumRenderingThreads=" + settings.Threads.ToString(Invariant),
                    "-dMaxBitmap=67108864", "-sCompression=" + settings.Compression, profileOption,
                    "-sPageList=" + PageList(batch), "-sOutputFile=" + prefix + "%04d.tif", "-f", Pdf);
                files.AddRange(Enumerable.Range(1, batch.Length)
                    .Select(index => Path.Combine(folder, prefix + index.ToString("D4", Invariant) + ".tif")));
            }

            var result = new OutputPage[selection.Length];
            for (int index = 0; index < result.Length; index++)
            {
                var tiff = Tiff.Read(files[index]);
                SourcePage page = selection[index];
                if (Math.Abs(tiff.Width - page.WidthPt * settings.Dpi / 72) > 1.1 ||
                    Math.Abs(tiff.Height - page.HeightPt * settings.Dpi / 72) > 1.1 ||
                    Math.Abs(tiff.DpiX - settings.Dpi) > 0.01 || Math.Abs(tiff.DpiY - settings.Dpi) > 0.01)
                    throw new InvalidDataException("O TIFF da página " + page.Number + " tem dimensões ou resolução inesperadas.");

                result[index] = new OutputPage { Path = files[index], Source = page };
            }
            return result;
        }

        public OutputPage[] PrepareEditable(IEnumerable<SourcePage> pages, bool textAsCurves, CancellationToken token)
        {
            SourcePage[] selection = pages.OrderBy(page => page.Number).ToArray();
            if (selection.Length == 0 || selection.Select(page => page.Number).Distinct().Count() != selection.Length)
                throw new ArgumentException("Selecione pelo menos uma página, sem duplicados.");

            var result = new List<OutputPage>(selection.Length);
            for (int offset = 0; offset < selection.Length; offset += 400)
            {
                SourcePage[] batch = selection.Skip(offset).Take(400).ToArray();
                string prefix = "pdf-" + offset.ToString(Invariant) + "-";
                Run(token, "-dPDFSTOPONERROR", "-dUseCropBox", "-sDEVICE=pdfwrite", "-dCompatibilityLevel=1.7",
                    "-dAutoRotatePages=/None", "-dPreserveAnnots=true", "-sColorConversionStrategy=LeaveColorUnchanged",
                    textAsCurves ? "-dNoOutputFonts" : null, "-sPageList=" + PageList(batch),
                    "-sOutputFile=" + prefix + "%04d.pdf", "-f", Pdf);

                for (int index = 0; index < batch.Length; index++)
                {
                    string path = Path.Combine(folder, prefix + (index + 1).ToString("D4", Invariant) + ".pdf");
                    if (!File.Exists(path) || Detect(path) != "pdf")
                        throw new InvalidDataException("Não foi possível preparar a página " + batch[index].Number + " para importação.");
                    result.Add(new OutputPage { Path = path, Source = batch[index] });
                }
            }
            return result.ToArray();
        }

        private void CheckSpace(long required)
        {
            var drive = new DriveInfo(Path.GetPathRoot(folder));
            if (drive.AvailableFreeSpace < required)
                throw new IOException("Espaço temporário insuficiente. São necessários cerca de " +
                    Math.Ceiling(required / 1048576d).ToString(Invariant) + " MB livres.");
        }

        private static string PageList(IEnumerable<SourcePage> pages)
        {
            return String.Join(",", pages.Select(page => page.Number.ToString(Invariant)));
        }

        private string Run(CancellationToken token, params string[] options)
        {
            token.ThrowIfCancellationRequested();
            var arguments = new[] { "-dBATCH", "-dNOPAUSE", "-dNOPROMPT", "-dSAFER" }
                .Concat(options.Where(option => option != null));
            var info = new ProcessStartInfo(executable, String.Join(" ", arguments.Select(Quote)))
            {
                WorkingDirectory = folder,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                RedirectStandardInput = true
            };

            foreach (string key in new[] { "GS_OPTIONS", "GS_LIB", "GS_FONTPATH", "GS_DEVICE" })
                info.EnvironmentVariables.Remove(key);
            var stdout = new StringBuilder();
            var stderr = new StringBuilder();
            using (Process process = new Process { StartInfo = info })
            {
                process.OutputDataReceived += (_, line) => Append(stdout, line.Data);
                process.ErrorDataReceived += (_, line) => Append(stderr, line.Data);
                if (!process.Start()) throw new IOException("Não foi possível iniciar o Ghostscript.");
                process.StandardInput.Close();
                process.BeginOutputReadLine();
                process.BeginErrorReadLine();
                using (token.Register(() => Stop(process)))
                {
                    if (!process.WaitForExit(30 * 60 * 1000))
                    {
                        Stop(process);
                        throw new TimeoutException("O Ghostscript excedeu 30 minutos nesta etapa. Experimente selecionar menos páginas.");
                    }
                    process.WaitForExit();
                    token.ThrowIfCancellationRequested();
                }

                string output = stdout.ToString();
                string errors = stderr.ToString();
                string log = output + "\n" + errors;
                if (Regex.IsMatch(log, @"password|invalidaccess.*decrypt|requires a password", RegexOptions.IgnoreCase) &&
                    (process.ExitCode != 0 || errors.Length != 0))
                    throw new InvalidDataException("O PDF está protegido por palavra-passe. Exporte uma cópia desbloqueada.");
                // Ghostscript also reports font fallback through resource lookups on stdout.
                if (FontWarning.IsMatch(log) || Regex.IsMatch(log, @"Loading font .*Substitute", RegexOptions.IgnoreCase))
                    throw new InvalidDataException("O Ghostscript não confirmou uma fonte externa ou detetou uma substituição. Volte a exportar com as fontes incorporadas ou convertidas em curvas.");
                if (process.ExitCode != 0 || errors.Length != 0 ||
                    Regex.IsMatch(log, @"(?im)^\s*(\*\*\*\*|Error:|Unrecoverable error)"))
                    throw new InvalidDataException("O Ghostscript encontrou um erro ou aviso. Verifique se o ficheiro abre sem erros e volte a exportá-lo.\n\n" +
                        String.Join("\n", (errors.Length == 0 ? output : errors)
                            .Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries).Reverse().Take(8).Reverse()));
                return output;
            }
        }

        private static void Append(StringBuilder target, string line)
        {
            if (line != null && target.Length < 8 * 1024 * 1024)
                target.AppendLine(line);
        }

        private static void Stop(Process process)
        {
            try { if (!process.HasExited) process.Kill(); }
            catch (InvalidOperationException) { }
            catch (System.ComponentModel.Win32Exception) { }
        }

        public static string Quote(string value)
        {
            // Escaping used by CommandLineToArgvW and .NET's Unix argument parser.
            return "\"" + Regex.Replace(value, @"(\\*)(""|$)", match =>
                new string('\\', match.Groups[1].Length * 2 + (match.Groups[2].Length > 0 ? 1 : 0)) +
                match.Groups[2].Value) + "\"";
        }

        public void Dispose()
        {
            foreach (string name in new[] { Pdf, "original.bin", "output.icc" })
            {
                try { File.Delete(Path.Combine(folder, name)); }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }
    }
}
