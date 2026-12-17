using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.Tasks;

namespace NightwishWin.Core;

/// <summary>The server answered with an error (text from the server or "HTTP code").</summary>
public sealed class ApiException(int code, string message) : Exception(message)
{
    public int Code { get; } = code;
}

/// <summary>401: the session cookie expired or the server was restarted.</summary>
public sealed class NotLoggedInException() : Exception(Loc.L("Not signed in", "Nicht angemeldet"));

/// <summary>Talks to the Nightwish Servermanager web API. The session cookie ("arkmon") lives in the cookie container.</summary>
public sealed class Api
{
    public Uri BaseUri { get; }
    private readonly HttpClient _http;
    private readonly CookieContainer _cookies = new();

    public Api(Uri baseUri)
    {
        BaseUri = baseUri;
        var handler = new HttpClientHandler { CookieContainer = _cookies, UseCookies = true };
        _http = new HttpClient(handler) { BaseAddress = baseUri, Timeout = TimeSpan.FromSeconds(20) };
        _http.DefaultRequestHeaders.UserAgent.ParseAdd("NightwishServermanager-Windows/" + AppInfo.Version);
    }

    public async Task<JsonNode> Get(string path)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, path);
        req.Headers.CacheControl = new System.Net.Http.Headers.CacheControlHeaderValue { NoCache = true };
        using var resp = await _http.SendAsync(req);
        return await Read(resp, false);
    }

    public async Task<JsonNode> Post(string path, Dictionary<string, object?> body, bool signingIn = false)
    {
        using var req = new HttpRequestMessage(HttpMethod.Post, path)
        {
            Content = new StringContent(JsonSerializer.Serialize(body), Encoding.UTF8, "application/json"),
        };
        req.Headers.Add("X-ARK-Monitor", "1");   // required by the server for every POST (CSRF protection)
        using var resp = await _http.SendAsync(req);
        return await Read(resp, signingIn);
    }

    private static async Task<JsonNode> Read(HttpResponseMessage resp, bool signingIn)
    {
        var text = await resp.Content.ReadAsStringAsync();
        var code = (int)resp.StatusCode;
        if (code == 401 && !signingIn) throw new NotLoggedInException();
        if (code < 200 || code >= 300) throw new ApiException(code, string.IsNullOrWhiteSpace(text) ? $"HTTP {code}" : text.Trim());
        if (string.IsNullOrWhiteSpace(text)) return new JsonObject();
        try { return JsonNode.Parse(text) ?? new JsonObject(); }
        catch (JsonException) { return new JsonObject { ["meldung"] = text.Trim() }; }
    }

    /// <summary>Returns true when two-factor sign-in is on and the 6-digit code is still needed.</summary>
    public async Task<bool> Login(string user, string password, string? code = null)
    {
        var body = new Dictionary<string, object?> { ["name"] = user, ["passwort"] = password };
        if (!string.IsNullOrWhiteSpace(code)) body["code"] = code.Trim();
        var answer = await Post("api/login", body, signingIn: true);
        return J.Bool(answer["zweiFaktor"]);
    }

    public async Task Logout()
    {
        try { await Post("api/logout", new()); } catch { /* signing out locally is enough */ }
    }
}
