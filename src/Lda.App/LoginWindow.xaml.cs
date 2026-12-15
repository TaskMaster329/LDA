using System.IO;
using System.Text.Json;
using System.Windows;
using Lda.Core;
using Lda.Core.Auth;

namespace Lda.App;

public partial class LoginWindow : Window
{
    private readonly IAuthenticationService _auth;
    private bool _passwordVisible;

    public bool EnteredLocalLab { get; private set; }

    public LoginWindow(IAuthenticationService auth)
    {
        _auth = auth;
        InitializeComponent();
        TxtVersion.Text = "LDA " + LdaPaths.GetVersion();
        BtnLocal.Visibility = auth.IsConfigured ? Visibility.Collapsed : Visibility.Visible;
        LoadRememberedUser();
    }

    private async void BtnLogin_Click(object sender, RoutedEventArgs e)
    {
        var user = TxtUser.Text.Trim();
        var password = CurrentPassword();
        if (user.Length == 0 || password.Length == 0)
        {
            TxtError.Text = "Укажите логин и пароль.";
            return;
        }
        if (user.Length > 128 || password.Length > 256)
        {
            TxtError.Text = "Слишком длинное значение.";
            return;
        }

        SetBusy(true);
        TxtError.Text = "";
        try
        {
            var result = await _auth.AuthenticateAsync(user, password);
            if (result.Status == AuthenticationStatus.Success)
            {
                RememberUser(user);
                DialogResult = true;
                return;
            }

            TxtError.Text = string.IsNullOrWhiteSpace(result.Message)
                ? "Вход не выполнен."
                : result.Message;
        }
        catch (Exception ex)
        {
            TxtError.Text = ex.Message;
        }
        finally
        {
            SetBusy(false);
        }
    }

    private void BtnLocal_Click(object sender, RoutedEventArgs e)
    {
        if (_auth.IsConfigured) return;
        RememberUser(TxtUser.Text.Trim());
        EnteredLocalLab = true;
        DialogResult = true;
    }

    private void BtnTogglePassword_Click(object sender, RoutedEventArgs e)
    {
        _passwordVisible = !_passwordVisible;
        if (_passwordVisible)
        {
            TxtPasswordPlain.Text = TxtPassword.Password;
            TxtPassword.Visibility = Visibility.Collapsed;
            TxtPasswordPlain.Visibility = Visibility.Visible;
            TxtEye.Text = "\uE7B3";
        }
        else
        {
            TxtPassword.Password = TxtPasswordPlain.Text;
            TxtPasswordPlain.Visibility = Visibility.Collapsed;
            TxtPassword.Visibility = Visibility.Visible;
        }
    }

    private string CurrentPassword() =>
        _passwordVisible ? TxtPasswordPlain.Text : TxtPassword.Password;

    private void SetBusy(bool busy)
    {
        BtnLogin.IsEnabled = !busy;
        BtnLocal.IsEnabled = !busy;
        TxtUser.IsEnabled = !busy;
        TxtPassword.IsEnabled = !busy;
        LoginProgress.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
    }

    private static string RememberPath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LDA", "login.json");

    private void LoadRememberedUser()
    {
        try
        {
            if (!File.Exists(RememberPath)) return;
            var saved = JsonSerializer.Deserialize<SavedLogin>(File.ReadAllText(RememberPath));
            if (string.IsNullOrWhiteSpace(saved?.UserName)) return;
            TxtUser.Text = saved.UserName;
            ChkRemember.IsChecked = true;
        }
        catch
        {
            /* ignore a broken local file */
        }
    }

    private void RememberUser(string user)
    {
        try
        {
            if (ChkRemember.IsChecked == true && user.Length > 0)
            {
                Directory.CreateDirectory(Path.GetDirectoryName(RememberPath)!);
                File.WriteAllText(RememberPath, JsonSerializer.Serialize(new SavedLogin { UserName = user }));
            }
            else if (File.Exists(RememberPath))
            {
                File.Delete(RememberPath);
            }
        }
        catch
        {
            /* remembering the name is optional */
        }
    }

    private sealed class SavedLogin
    {
        public string UserName { get; set; } = "";
    }
}
