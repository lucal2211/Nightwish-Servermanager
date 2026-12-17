using System;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace NightwishWin;

/// <summary>Demo screenshots for the README and the release check: --demo --shot NAME [--page ark|dashboard|...] [--open ID] [--out DIR].</summary>
public static class Screenshot
{
    public static async Task TakeAndExit(MainWindow w, string name)
    {
        w.Width = 1240;
        w.Height = 760;
        if (App.Option("--page") is string page) w.Navigate(page);
        if (App.Option("--open") is string id) MainWindow.OpenServer(id);
        if (App.Option("--tab") is string tab) w.SelectServerTab(tab);
        App.Trace("shot: navigated");
        await Task.Delay(2500);
        App.Trace($"shot: render {((FrameworkElement)w.Content).ActualWidth}x{((FrameworkElement)w.Content).ActualHeight} bg={w.Background} theme={Application.Current.ThemeMode.Value} title={w.Title}");
        w.UpdateLayout();

        var root = (FrameworkElement)w.Content;
        var dpi = VisualTreeHelper.GetDpi(w);
        var bmp = new RenderTargetBitmap((int)(root.ActualWidth * dpi.DpiScaleX), (int)(root.ActualHeight * dpi.DpiScaleY),
                                         96 * dpi.DpiScaleX, 96 * dpi.DpiScaleY, PixelFormats.Pbgra32);
        // the window background (Mica or theme colour) is not part of the content: paint it first
        var bg = new DrawingVisual();
        using (var dc = bg.RenderOpen())
            dc.DrawRectangle(w.Background is SolidColorBrush { Color.A: 255 } b ? b : (Brush?)Application.Current.TryFindResource("ApplicationBackgroundBrush") ?? SystemColors.WindowBrush,
                             null, new Rect(0, 0, root.ActualWidth, root.ActualHeight));
        bmp.Render(bg);
        bmp.Render(root);

        var dir = App.Option("--out") ?? Environment.CurrentDirectory;
        Directory.CreateDirectory(dir);
        var enc = new PngBitmapEncoder();
        enc.Frames.Add(BitmapFrame.Create(bmp));
        using (var f = File.Create(Path.Combine(dir, name + ".png"))) enc.Save(f);
        App.Trace("shot: saved");
        Application.Current.Shutdown();
    }
}
