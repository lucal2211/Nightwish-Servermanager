using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using NightwishWin.Core;

namespace NightwishWin;

/// <summary>
/// Check against a real (test) Servermanager without clicking: --selftest URL USER PASSWORDFILE --out FILE.
/// Signs in, loads every page and every server tab, and writes what worked to the out file. Exit code 0 = all fine.
/// </summary>
public static class SelfTest
{
    public static async Task Run(string url, string user, string passwordFile)
    {
        var log = new List<string>();
        var failed = 0;
        void Ok(string s) => log.Add("OK   " + s);
        void Fail(string s) { log.Add("FAIL " + s); failed++; }
        var errors = new List<string>();
        Application.Current.DispatcherUnhandledException += (_, e) => { errors.Add(e.Exception.GetType().Name + ": " + e.Exception.Message); e.Handled = true; };

        var model = AppModel.Shared;
        try
        {
            var pw = File.ReadAllText(passwordFile).Trim();
            await model.SignIn(url, user, pw, "");
            if (model.SignedIn) Ok($"sign-in as {model.Me}, rights: {string.Join(",", model.Permissions.Rights)}"); else Fail("sign-in: " + model.LastError);

            Ok($"api/info: version {model.Backend.Version}, {model.Backend.Edition}, {model.Backend.Features.Count} features");
            Ok($"games shown: {string.Join(", ", model.GamesShown)}; servers: {string.Join(", ", model.Servers.Select(s => $"{s.Name}({s.Game},{s.StatusText})"))}");
            if (model.LastError is not null) Fail("refresh: " + model.LastError);

            // wrong password must be refused with the server's text
            var bad = new Api(AppModel.Normalize(url)!);
            try { await bad.Login(user, "wrong-password-123"); Fail("wrong password was accepted"); }
            catch (ApiException e) { Ok($"wrong password refused ({e.Code}): {e.Message}"); }

            foreach (var path in new[] { "api/system", "api/verlauf?stunden=24", "api/spieler", "api/aktionen?n=20", "api/benutzer", "api/pflege", "api/wochenbericht", "api/managerupdate", "api/apischluessel", "api/v1/servers" })
            {
                try { var r = await model.Get(path); Ok($"{path}: {Short(r.ToJsonString())}"); }
                catch (Exception e) when (e.Message.Contains("Pro-Version") || e.Message.Contains("Pro version")) { Ok($"{path}: Pro only ({e.Message})"); }
                catch (Exception e) { Fail($"{path}: {e.Message}"); }
            }

            var w = new MainWindow();
            w.Show();
            var pages = new List<string> { "dashboard", "ark:history", "ark:players", "ark:message", "ark:all", "activity", "users", "settings", "maintenance", "report", "updates", "apikeys" };
            pages.AddRange(model.GamesShown.Select(g => "game:" + g));
            pages.AddRange(model.Servers.Select(s => "server:" + s.Id));
            foreach (var p in pages)
            {
                var before = errors.Count;
                w.Navigate(p);
                await Task.Delay(1500);
                if (p.StartsWith("server:"))
                    foreach (var tab in new[] { "Players", "History", "Verlauf", "Console", "Backups", "Logs" })
                    {
                        w.SelectServerTab(tab);
                        await Task.Delay(1500);
                    }
                if (errors.Count > before) Fail($"page {p}: {string.Join(" | ", errors.Skip(before))}");
                else Ok($"page {p}: {(model.LastError is null ? "no error" : "status line: " + model.LastError)}");
            }

            foreach (var s in model.Servers.Where(s => !s.IsArk).Take(1))
            {
                try { var r = await model.Get($"api/spiel/verlauf?id={J.Q(s.Key)}&stunden=24"); Ok($"history {s.Name}: {Short(r.ToJsonString())}"); }
                catch (Exception e) { Fail($"history {s.Name}: {e.Message}"); }
            }
            await NightwishWin.Pages.AppUpdate.Check();
            if (NightwishWin.Pages.AppUpdate.Latest is null) Fail("app update check: no answer from GitHub"); else Ok($"app update check: latest {NightwishWin.Pages.AppUpdate.Latest}, this {AppInfo.Version}, newer: {NightwishWin.Pages.AppUpdate.Available}");

            // a harmless action through the app's control path: "updatecheck" on the first ARK server
            if (model.Servers.FirstOrDefault(s => s.IsArk) is GameServer ark)
                Ok($"control updatecheck {ark.Name}: {await model.Control(ark, "updatecheck")}");

            await model.Refresh();
            Ok("refresh after pages: " + (model.LastError ?? "no error"));
            w.Close();
        }
        catch (Exception e)
        {
            Fail("exception: " + e);
        }
        log.Add(failed == 0 ? "RESULT: all checks passed" : $"RESULT: {failed} checks failed");
        File.WriteAllLines(App.Option("--out") ?? "selftest.txt", log);
        Application.Current.Shutdown(failed == 0 ? 0 : 1);
    }

    private static string Short(string s) => s.Length > 160 ? s[..160] + " …" : s;
}
