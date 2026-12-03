using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using ImportarTiff;

internal static class Program
{
    private static void Main(string[] args)
    {
        if (args.Length < 2) throw new ArgumentException("Expected Ghostscript executable and fixture directory.");
        string gs = args[0];
        string fixtures = args[1];
        bool large = args.Contains("--large");
        string root = Path.Combine(Path.GetTempPath(), "tiff import " + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        try
        {
            void Run(string source, Action<Artwork> action, RenderSettings settings = null)
            {
                string job = Path.Combine(root, Guid.NewGuid().ToString("N"));
                Directory.CreateDirectory(job);
                using (var artwork = new Artwork(gs, job, Path.Combine(fixtures, source),
                    settings ?? new RenderSettings(), CancellationToken.None))
                    action(artwork);
            }

            var clock = Stopwatch.StartNew();
            Run("cartaz português.ai", artwork =>
            {
                Assert(artwork.Pages.Length == 3, "page count");
                Assert(artwork.Pages[1].WidthPt == 672 && artwork.Pages[1].HeightPt == 456,
                    "inherited MediaBox, CropBox, rotation and UserUnit");
                Console.WriteLine("Inspect: " + clock.ElapsedMilliseconds + " ms");
                clock.Restart();
                Assert(artwork.Thumbnails(artwork.Pages, CancellationToken.None).All(File.Exists), "thumbnails");
                Console.WriteLine("3 thumbnails: " + clock.ElapsedMilliseconds + " ms");
                clock.Restart();
                var result = artwork.Render(new[] { artwork.Pages[2], artwork.Pages[1] }, CancellationToken.None);
                Assert(result.Select(page => page.Source.Number).SequenceEqual(new[] { 2, 3 }), "selected order");
                Assert(Tiff.Read(result[0].Path).Width == 2800 && Tiff.Read(result[0].Path).Height == 1900, "CMYK TIFF page 2");
                Assert(!File.Exists(Path.Combine(Path.GetDirectoryName(result[0].Path), "tiff-0-0003.tif")), "only two TIFFs");
                Console.WriteLine("2 TIFFs (LZW): " + clock.ElapsedMilliseconds + " ms, " + result.Sum(page => new FileInfo(page.Path).Length) + " bytes");
            });
            clock.Restart();
            Run("cartaz português.ai", artwork =>
            {
                clock.Restart();
                var result = artwork.Render(artwork.Pages.Skip(1), CancellationToken.None);
                Console.WriteLine("2 TIFFs (uncompressed): " + clock.ElapsedMilliseconds + " ms, " + result.Sum(page => new FileInfo(page.Path).Length) + " bytes");
            }, new RenderSettings { Compression = "none" });
            Run("cartaz português.ai", artwork =>
            {
                var result = artwork.PrepareEditable(new[] { artwork.Pages[2], artwork.Pages[1] }, false, CancellationToken.None);
                Assert(result.Select(page => page.Source.Number).SequenceEqual(new[] { 2, 3 }), "editable page order");
                foreach (var page in result)
                {
                    Run(page.Path, split =>
                    {
                        var geometry = split.Pages.Single();
                        Assert(Math.Abs(geometry.WidthPt - page.Source.WidthPt) < 0.1 &&
                            Math.Abs(geometry.HeightPt - page.Source.HeightPt) < 0.1, "editable page dimensions");
                    });
                }
            });
            Run("legacy.eps", artwork =>
            {
                Assert(artwork.Pages.Single().WidthPt == 144 && artwork.Pages[0].HeightPt == 216, "EPS BoundingBox");
                Assert(Tiff.Read(artwork.Render(artwork.Pages, CancellationToken.None)[0].Path).Width == 600, "EPS output");
            });
            Run("small.pdf", artwork => Assert(artwork.Render(artwork.Pages, CancellationToken.None).Length == 1, "single page"));
            Run("separation.pdf", artwork => Assert(artwork.Render(artwork.Pages, CancellationToken.None).Length == 1, "spot and gradient"));
            if (File.Exists(Path.Combine(fixtures, "embedded-font.pdf")))
            {
                Run("embedded-font.pdf", artwork => Assert(artwork.Render(artwork.Pages, CancellationToken.None).Length == 1, "embedded font"));
                Run("embedded-font.pdf", artwork =>
                {
                    var editable = artwork.PrepareEditable(artwork.Pages, false, CancellationToken.None).Single();
                    Assert(ReadPdfText(gs, editable.Path).Contains("Impressão"), "editable text retained");
                });
                Run("embedded-font.pdf", artwork =>
                {
                    var outlined = artwork.PrepareEditable(artwork.Pages, true, CancellationToken.None).Single();
                    Assert(String.IsNullOrWhiteSpace(ReadPdfText(gs, outlined.Path)), "outlined text no longer searchable");
                });
            }
            if (File.Exists(Path.Combine(fixtures, "protected.pdf")))
                ExpectError(() => Run("protected.pdf", _ => { }), "palavra-passe");
            if (args.Length >= 4 && args[2] == "--icc")
                Run("small.pdf", artwork => Assert(artwork.Render(artwork.Pages, CancellationToken.None).Length == 1, "configured ICC"),
                    new RenderSettings { OutputProfile = args[3] });
            if (large)
            {
                for (int threads = 1; threads <= 2; threads++)
                {
                    Run("large.pdf", artwork =>
                    {
                        Assert(artwork.EstimateRasterMemory(artwork.Pages) > 4e9 && artwork.EstimateDisk(artwork.Pages) > 1e9, "large-format estimates");
                        clock.Restart();
                        var page = artwork.Render(artwork.Pages, CancellationToken.None).Single();
                        var tiff = Tiff.Read(page.Path);
                        Assert(Math.Abs(tiff.Width - 23625) <= 1 && Math.Abs(tiff.Height - 11812.5) <= 1, "2 × 1 m format");
                        Console.WriteLine("Large TIFF (LZW, " + threads + " threads): " + clock.ElapsedMilliseconds + " ms, " + new FileInfo(page.Path).Length + " bytes");
                    }, new RenderSettings { Threads = threads });
                }
            }
            ExpectError(() => Run("missing.pdf", artwork => artwork.Render(artwork.Pages, CancellationToken.None)), "fonte");
            ExpectError(() => Run("broken.pdf", _ => { }), "Ghostscript");
            ExpectError(() => Run("fake.pdf", _ => { }), "Formato");
            Console.WriteLine("Renderer tests passed.");
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    private static void Assert(bool condition, string description)
    {
        if (!condition) throw new Exception("Failed: " + description);
    }

    private static string ReadPdfText(string ghostscript, string path)
    {
        var start = new ProcessStartInfo(ghostscript) { RedirectStandardOutput = true, UseShellExecute = false };
        foreach (string argument in new[] { "-q", "-dSAFER", "-dBATCH", "-dNOPAUSE", "-sDEVICE=txtwrite",
            "-dTextFormat=3", "-sOutputFile=-", "-f", path }) start.ArgumentList.Add(argument);
        using var process = Process.Start(start);
        string text = process.StandardOutput.ReadToEnd();
        process.WaitForExit();
        Assert(process.ExitCode == 0, "PDF text extraction");
        return text;
    }

    private static void ExpectError(Action action, string message)
    {
        try { action(); }
        catch (InvalidDataException exception) when (exception.Message.Contains(message)) { return; }
        throw new Exception("Expected error containing " + message);
    }
}
