using System;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;
using NightwishWin.Core;

namespace NightwishWin.Pages;

/// <summary>Small builders so the pages read like the layout they produce.</summary>
public static class Ui
{
    public static Style Res(string key) => (Style)Application.Current.FindResource(key);

    public static TextBlock Text(string text, double size = 14, bool bold = false, bool wrap = false) => new()
    {
        Text = text,
        FontSize = size,
        FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
        TextWrapping = wrap ? TextWrapping.Wrap : TextWrapping.NoWrap,
        TextTrimming = wrap ? TextTrimming.None : TextTrimming.CharacterEllipsis,
        VerticalAlignment = VerticalAlignment.Center,
    };

    public static TextBlock Caption(string text, bool wrap = false)
    {
        var t = new TextBlock { Text = text, Style = Res("Caption"), TextWrapping = wrap ? TextWrapping.Wrap : TextWrapping.NoWrap, VerticalAlignment = VerticalAlignment.Center };
        if (!wrap) t.TextTrimming = TextTrimming.CharacterEllipsis;
        return t;
    }

    public static TextBlock Section(string text) => new() { Text = text, Style = Res("SectionTitle") };

    public static TextBlock Icon(string glyph, double size = 16) => new() { Text = glyph, Style = Res("Icon"), FontSize = size };

    public static Border Card(UIElement child, Thickness? margin = null) => new()
    {
        Style = Res("Card"),
        Child = child,
        Margin = margin ?? new Thickness(0, 0, 0, 8),
    };

    public static Ellipse Dot(string kind, double size = 10) => new()
    {
        Width = size,
        Height = size,
        Fill = MainWindow.StatusBrush(kind),
        VerticalAlignment = VerticalAlignment.Center,
    };

    public static Button Button(string text, Func<Task> click, string? glyph = null, bool accent = false)
    {
        var content = new StackPanel { Orientation = Orientation.Horizontal };
        if (glyph is not null) content.Children.Add(new TextBlock { Text = glyph, Style = Res("Icon"), FontSize = 14, Margin = new Thickness(0, 0, text.Length > 0 ? 8 : 0, 0) });
        if (text.Length > 0) content.Children.Add(new TextBlock { Text = text, VerticalAlignment = VerticalAlignment.Center });
        var b = new Button { Content = content, Padding = new Thickness(12, 6, 12, 6), Margin = new Thickness(6, 0, 0, 0) };
        if (accent && Application.Current.TryFindResource("AccentButtonStyle") is Style s) b.Style = s;
        b.Click += async (_, _) =>
        {
            b.IsEnabled = false;
            try { await click(); }
            catch (Exception e) { Message(AppModel.Message(e)); }
            finally { b.IsEnabled = true; }
        };
        return b;
    }

    public static StackPanel Row(params UIElement[] children)
    {
        var p = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var c in children) p.Children.Add(c);
        return p;
    }

    /// <summary>A setting row like in Windows Settings: title + description on the left, control on the right.</summary>
    public static Border SettingRow(string title, string? description, UIElement control, string? glyph = null)
    {
        var g = new Grid();
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        if (glyph is not null) g.Children.Add(new TextBlock { Text = glyph, Style = Res("Icon"), FontSize = 18, Margin = new Thickness(0, 0, 16, 0) });
        var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        left.Children.Add(Text(title));
        if (!string.IsNullOrEmpty(description)) left.Children.Add(Caption(description, wrap: true));
        Grid.SetColumn(left, 1);
        g.Children.Add(left);
        if (control is FrameworkElement fe) { fe.VerticalAlignment = VerticalAlignment.Center; fe.Margin = new Thickness(16, 0, 0, 0); }
        Grid.SetColumn(control, 2);
        g.Children.Add(control);
        return Card(g, new Thickness(0, 0, 0, 4));
    }

    public static void Message(string text, string? title = null) =>
        MessageBox.Show(Window(), text, title ?? "Nightwish Servermanager", MessageBoxButton.OK, MessageBoxImage.Information);

    public static bool Confirm(string text, string? title = null) =>
        MessageBox.Show(Window(), text, title ?? "Nightwish Servermanager", MessageBoxButton.YesNo, MessageBoxImage.Question) == MessageBoxResult.Yes;

    private static Window Window() => MainWindow.Current ?? Application.Current.MainWindow!;

    /// <summary>Asks for the warning time before a stop or restart when players are online. Null: cancelled.</summary>
    public static int? AskWarnMinutes(string serverNames, string action, int players)
    {
        if (players == 0)
            return Confirm(Loc.L($"{action}: {serverNames}?", $"{action}: {serverNames}?")) ? 0 : null;
        var dlg = new WarnDialog(serverNames, action, players) { Owner = Window() };
        return dlg.ShowDialog() == true ? dlg.Minutes : null;
    }

    public static ScrollViewer Scroll(UIElement content) => new()
    {
        Content = content,
        VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
        HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
        Padding = new Thickness(0, 0, 12, 0),
    };

    public static TextBox Mono(bool readOnly = true) => new()
    {
        FontFamily = new FontFamily("Cascadia Mono, Consolas"),
        FontSize = 12.5,
        IsReadOnly = readOnly,
        TextWrapping = TextWrapping.NoWrap,
        AcceptsReturn = true,
        VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
        HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
    };
}

/// <summary>"Warn the players N minutes before" for stop and restart.</summary>
public sealed class WarnDialog : Window
{
    private readonly ComboBox _box = new() { Width = 160 };
    public int Minutes => _box.SelectedItem is ComboBoxItem { Tag: int m } ? m : 0;

    public WarnDialog(string names, string action, int players)
    {
        Title = action;
        SizeToContent = SizeToContent.WidthAndHeight;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        foreach (var m in new[] { 0, 1, 5, 10, 15, 30 })
            _box.Items.Add(new ComboBoxItem { Content = m == 0 ? Loc.L("Now, no warning", "Sofort, ohne Warnung") : Loc.L($"Warn {m} min before", $"{m} min vorher warnen"), Tag = m });
        _box.SelectedIndex = 2;
        var p = new StackPanel { Margin = new Thickness(24), MaxWidth = 440 };
        p.Children.Add(Ui.Text($"{action}: {names}", 16, bold: true, wrap: true));
        p.Children.Add(new TextBlock
        {
            Text = Loc.L($"{players} players are online. They get a message in the game and the server is saved before it stops.",
                         $"{players} Spieler sind online. Sie bekommen eine Nachricht im Spiel und der Server wird vor dem Stopp gespeichert."),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 8, 0, 16),
        });
        p.Children.Add(_box);
        var ok = new Button { Content = action, IsDefault = true, Padding = new Thickness(16, 6, 16, 6), Margin = new Thickness(0, 0, 8, 0) };
        if (Application.Current.TryFindResource("AccentButtonStyle") is Style s) ok.Style = s;
        ok.Click += (_, _) => DialogResult = true;
        var cancel = new Button { Content = Loc.L("Cancel", "Abbrechen"), IsCancel = true, Padding = new Thickness(16, 6, 16, 6) };
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 20, 0, 0) };
        buttons.Children.Add(ok);
        buttons.Children.Add(cancel);
        p.Children.Add(buttons);
        Content = p;
    }
}
