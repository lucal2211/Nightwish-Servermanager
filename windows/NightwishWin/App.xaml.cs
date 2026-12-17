using System;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using NightwishWin.Core;

namespace NightwishWin;

public partial class App : Application
{
    private const string InstanceName = "NightwishServermanager.Windows";
    private Mutex? _single;
    private EventWaitHandle? _showSignal;

    public TrayIcon? Tray { get; private set; }
    public static string[] Args { get; private set; } = [];

    public static string? Option(string name)
    {
        var i = Array.FindIndex(Args, a => string.Equals(a, name, StringComparison.OrdinalIgnoreCase));
        return i >= 0 && i + 1 < Args.Length ? Args[i + 1] : null;
    }

    /// <summary>--trace FILE: writes the start steps to a file (for the build checks).</summary>
    public static void Trace(string msg) { if (Option("--trace") is string f) try { System.IO.File.AppendAllText(f, $"{DateTime.Now:HH:mm:ss.fff} {msg}\n"); } catch { } }

    public static bool Flag(string name) => Args.Any(a => string.Equals(a, name, StringComparison.OrdinalIgnoreCase));

    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        Args = e.Args;
        Trace("startup");
        DispatcherUnhandledException += (_, ex) =>
        {
            // keep the app alive; write what happened next to the settings for bug reports
            try
            {
                var dir = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Nightwish Servermanager");
                System.IO.Directory.CreateDirectory(dir);
                System.IO.File.AppendAllText(System.IO.Path.Combine(dir, "fehler.log"), $"{DateTime.Now:s} {ex.Exception}\n\n");
            }
            catch { }
            ex.Handled = true;
            if (Flag("--demo")) Shutdown(3);
        };
        var demo = Flag("--demo");

        // one instance: a second start only brings the running window to the front
        if (!demo)
        {
            _single = new Mutex(true, InstanceName, out var first);
            _showSignal = new EventWaitHandle(false, EventResetMode.AutoReset, InstanceName + ".show");
            if (!first)
            {
                _showSignal.Set();
                Shutdown();
                return;
            }
            var signal = _showSignal;
            new Thread(() => { while (signal.WaitOne()) Dispatcher.Invoke(ShowMain); }) { IsBackground = true }.Start();
        }

        var model = AppModel.Shared;
        if (model.Settings.Language != "auto") Loc.German = model.Settings.Language == "de";
        Trace("theme");
        ApplyTheme(Option("--theme") ?? model.Settings.Theme);

        if (Option("--selftest") is string testUrl)
        {
            var i = Array.FindIndex(Args, a => a == "--selftest");
            await SelfTest.Run(testUrl, Args.ElementAtOrDefault(i + 2) ?? "", Args.ElementAtOrDefault(i + 3) ?? "");
            return;
        }

        if (demo)
        {
            if (Option("--lang") is string lang) Loc.German = lang == "de";
            Trace("demo: load");
            model.LoadDemo();
            Trace("demo: window");
            var w = new MainWindow();
            Trace("demo: show");
            w.Show();
            Trace("demo: shown");
            if (Option("--shot") is string shot) await Screenshot.TakeAndExit(w, shot);
            return;
        }

        Tray = new TrayIcon();
        var resumed = await model.TryResume();
        if (!Flag("--tray") || !resumed) ShowMain();
        new ServerWatcher(model, Tray);
        _ = NightwishWin.Pages.AppUpdate.Check();   // shows "new" next to Updates in the sidebar
    }

    public void ShowMain()
    {
        var w = Windows.OfType<MainWindow>().FirstOrDefault() ?? new MainWindow();
        if (!w.IsVisible) w.Show();
        if (w.WindowState == WindowState.Minimized) w.WindowState = WindowState.Normal;
        w.Activate();
        w.Topmost = true;
        w.Topmost = false;
    }

    public static void ApplyTheme(string theme)
    {
        Current.ThemeMode = theme switch
        {
            "light" => ThemeMode.Light,
            "dark" => ThemeMode.Dark,
            _ => ThemeMode.System,
        };
    }

    public void Quit()
    {
        Tray?.Dispose();
        Shutdown();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        Tray?.Dispose();
        _single?.Dispose();
        base.OnExit(e);
    }

    public static Task Ui(Action a) => Current.Dispatcher.InvokeAsync(a).Task;
}
