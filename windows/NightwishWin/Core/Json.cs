using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace NightwishWin.Core;

/// <summary>Loose JSON helpers: the PowerShell backend sends numbers as strings at times and one-element lists as plain objects.</summary>
public static class J
{
    public static string Str(JsonNode? n)
    {
        if (n is not JsonValue v) return "";
        return v.GetValueKind() switch
        {
            JsonValueKind.String => v.GetValue<string>(),
            JsonValueKind.Number => v.ToJsonString(),
            JsonValueKind.True => "true",
            JsonValueKind.False => "false",
            _ => "",
        };
    }

    public static double? Dbl(JsonNode? n)
    {
        if (n is not JsonValue v) return null;
        // ToJsonString works for parsed values and for values built in code (int, double, ...)
        if (v.GetValueKind() == JsonValueKind.Number) return double.Parse(v.ToJsonString(), CultureInfo.InvariantCulture);
        return double.TryParse(Str(n), NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? d : null;
    }

    public static int? Int(JsonNode? n) => Dbl(n) is double d ? (int)Math.Round(d) : null;

    public static bool Bool(JsonNode? n)
    {
        if (n is not JsonValue v) return false;
        return v.GetValueKind() switch
        {
            JsonValueKind.True => true,
            JsonValueKind.Number => v.ToJsonString() != "0",
            JsonValueKind.String => v.GetValue<string>() is "true" or "1",
            _ => false,
        };
    }

    public static List<JsonObject> Objects(JsonNode? n) => n switch
    {
        JsonArray a => a.OfType<JsonObject>().ToList(),
        JsonObject o => [o],
        _ => [],
    };

    public static List<string> Strings(JsonNode? n) => n switch
    {
        JsonArray a => a.Select(Str).Where(s => s.Length > 0).ToList(),
        JsonValue => Str(n) is { Length: > 0 } s ? [s] : [],
        _ => [],
    };

    /// <summary>"2026-12-16T10:30:00" (local time of the server) or "2026-12-16".</summary>
    public static DateTime? Date(JsonNode? n)
    {
        var s = Str(n);
        if (s.Length == 0) return null;
        if (s.Length >= 19 && DateTime.TryParseExact(s[..19], "yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture, DateTimeStyles.AssumeLocal, out var d)) return d;
        if (s.Length >= 10 && DateTime.TryParseExact(s[..10], "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.AssumeLocal, out d)) return d;
        return DateTime.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.AssumeLocal, out d) ? d : null;
    }

    /// <summary>The server's answer text: "meldung", "antwort" or "ergebnis" (list).</summary>
    public static string ResultText(JsonNode? r)
    {
        if (Str(r?["meldung"]) is { Length: > 0 } m) return m;
        if (Str(r?["antwort"]) is { Length: > 0 } a) return a;
        var e = Strings(r?["ergebnis"]);
        return e.Count > 0 ? string.Join("\n", e) : Loc.L("Done", "Erledigt");
    }

    public static string Q(string s) => Uri.EscapeDataString(s);
}
