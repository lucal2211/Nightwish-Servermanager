using System.Globalization;
using System.Reflection;

namespace NightwishWin.Core;

/// <summary>English and German, chosen by the Windows display language (or the setting in the app).</summary>
public static class Loc
{
    public static bool German { get; set; } = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de";

    public static string L(string en, string de) => German ? de : en;
}

public static class AppInfo
{
    public static string Version { get; } =
        Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion.Split('+')[0] ?? "1.0.0";
}
