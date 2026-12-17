using System.Globalization;
using System.Reflection;

namespace NightwishWin.Core;

/// <summary>English and German, chosen by the Windows display language (or the setting in the app).</summary>
public static class Loc
{
    private static bool _german = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de";

    /// <summary>Also switches date and number formats when they don't match the chosen language.</summary>
    public static bool German
    {
        get => _german;
        set
        {
            _german = value;
            if ((CultureInfo.CurrentCulture.TwoLetterISOLanguageName == "de") == value) return;
            var c = new CultureInfo(value ? "de-DE" : "en-US");
            CultureInfo.CurrentCulture = c;
            CultureInfo.DefaultThreadCurrentCulture = c;
        }
    }

    private static readonly CultureInfo Original = CultureInfo.CurrentCulture;

    /// <summary>Culture for dates: the Windows one if it matches the chosen language, else de-DE / en-US.</summary>
    public static CultureInfo Culture => (Original.TwoLetterISOLanguageName == "de") == German ? Original : new CultureInfo(German ? "de-DE" : "en-US");

    public static string L(string en, string de) => German ? de : en;
}

public static class AppInfo
{
    public static string Version { get; } =
        Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion.Split('+')[0] ?? "1.0.0";
}
