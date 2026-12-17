using System;
using System.IO;
using System.Text.Json;
using Microsoft.Win32;

namespace NightwishWin.Core;

/// <summary>App settings in %APPDATA%\Nightwish Servermanager\app.json (the password is in the Credential Manager).</summary>
public sealed class Settings
{
    public string ServerUrl { get; set; } = "";
    public string UserName { get; set; } = "";
    public bool NotifyServerDown { get; set; } = true;
    public bool NotifyPlayers { get; set; }
    public bool CloseToTray { get; set; } = true;
    public bool TrayHintShown { get; set; }
    /// <summary>"system", "light" or "dark".</summary>
    public string Theme { get; set; } = "system";
    /// <summary>"auto", "de" or "en".</summary>
    public string Language { get; set; } = "auto";
    public double WindowWidth { get; set; } = 1240;
    public double WindowHeight { get; set; } = 780;

    private static readonly string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Nightwish Servermanager");
    private static readonly string FilePath = Path.Combine(Folder, "app.json");
    private static readonly JsonSerializerOptions Options = new() { WriteIndented = true };

    public static Settings Load()
    {
        try
        {
            if (File.Exists(FilePath)) return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath)) ?? new Settings();
        }
        catch { /* broken file: start with defaults */ }
        return new Settings();
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(Folder);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this, Options));
        }
        catch { /* not critical */ }
    }

    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string RunName = "Nightwish Servermanager";

    /// <summary>Start with Windows (in the notification area).</summary>
    public static bool Autostart
    {
        get
        {
            using var k = Registry.CurrentUser.OpenSubKey(RunKey);
            return k?.GetValue(RunName) is string;
        }
        set
        {
            using var k = Registry.CurrentUser.CreateSubKey(RunKey);
            if (value) k.SetValue(RunName, $"\"{Environment.ProcessPath}\" --tray");
            else k.DeleteValue(RunName, false);
        }
    }
}
