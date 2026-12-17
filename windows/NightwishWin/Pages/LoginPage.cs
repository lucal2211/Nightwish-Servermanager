using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using NightwishWin.Core;

namespace NightwishWin.Pages;

/// <summary>Sign-in: address of the Servermanager, user, password and (when two-factor sign-in is on) the code.</summary>
public sealed class LoginPage : UserControl
{
    private readonly AppModel _model = AppModel.Shared;
    private readonly TextBox _url = new();
    private readonly TextBox _user = new();
    private readonly PasswordBox _pw = new();
    private readonly TextBox _code = new() { MaxLength = 6 };
    private readonly StackPanel _codeRow = new() { Visibility = Visibility.Collapsed };
    private readonly TextBlock _error = new() { Foreground = (Brush)Application.Current.FindResource("StatusError"), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 12, 0, 0) };
    private readonly Button _go = new() { IsDefault = true, Padding = new Thickness(16, 8, 16, 8), Margin = new Thickness(0, 20, 0, 0), HorizontalAlignment = HorizontalAlignment.Stretch };

    public LoginPage()
    {
        _url.Text = _model.Settings.ServerUrl;
        _user.Text = _model.Settings.UserName;
        if (Application.Current.TryFindResource("AccentButtonStyle") is Style s) _go.Style = s;
        _go.Content = Loc.L("Sign in", "Anmelden");
        _go.Click += async (_, _) => await SignIn();

        var p = new StackPanel { Width = 360, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center };
        p.Children.Add(new Image { Source = new BitmapImage(new System.Uri("pack://application:,,,/Assets/emblem.png")), Width = 84, Height = 84, Margin = new Thickness(0, 0, 0, 12) });
        p.Children.Add(new TextBlock { Text = "Nightwish Servermanager", FontSize = 24, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center });
        p.Children.Add(new TextBlock
        {
            Text = Loc.L("Sign in with your Servermanager account.", "Melde dich mit deinem Servermanager-Konto an."),
            Style = Ui.Res("Caption"), HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 4, 0, 24),
        });
        Field(p, Loc.L("Address", "Adresse"), _url, Loc.L("e.g. servers.example.com or localhost:8090", "z. B. server.example.de oder localhost:8090"));
        Field(p, Loc.L("User name", "Benutzername"), _user);
        Field(p, Loc.L("Password", "Passwort"), _pw);
        Field(_codeRow, Loc.L("Code from your authenticator app", "Code aus deiner Authenticator-App"), _code);
        p.Children.Add(_codeRow);
        p.Children.Add(_go);
        p.Children.Add(_error);
        Content = new Grid { Children = { p } };

        _model.PropertyChanged += OnModel;
        Unloaded += (_, _) => _model.PropertyChanged -= OnModel;
        Loaded += (_, _) => { (_url.Text.Length == 0 ? _url : _user.Text.Length == 0 ? _user : (Control)_pw).Focus(); Show(); };
    }

    private static void Field(Panel p, string label, Control box, string? hint = null)
    {
        p.Children.Add(new TextBlock { Text = label, Margin = new Thickness(0, 10, 0, 4) });
        p.Children.Add(box);
        if (hint is not null) p.Children.Add(new TextBlock { Text = hint, Style = Ui.Res("Caption"), Margin = new Thickness(0, 3, 0, 0) });
    }

    private void OnModel(object? sender, PropertyChangedEventArgs e) => Show();

    private void Show()
    {
        _error.Text = _model.LastError ?? "";
        _codeRow.Visibility = _model.NeedsCode ? Visibility.Visible : Visibility.Collapsed;
        if (_model.NeedsCode) _code.Focus();
    }

    private async System.Threading.Tasks.Task SignIn()
    {
        _go.IsEnabled = false;
        _go.Content = Loc.L("Signing in …", "Anmelden …");
        await _model.SignIn(_url.Text, _user.Text.Trim(), _pw.Password, _code.Text);
        _go.IsEnabled = true;
        _go.Content = Loc.L("Sign in", "Anmelden");
        Show();
    }
}
