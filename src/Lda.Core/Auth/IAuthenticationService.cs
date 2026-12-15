namespace Lda.Core.Auth;

/// <summary>
/// Точка подключения настоящей проверки учётных данных.
/// Пока поставщик не задан, реализация не возвращает успешный вход.
/// </summary>
public interface IAuthenticationService
{
    bool IsConfigured { get; }

    Task<AuthenticationResult> AuthenticateAsync(string userName, string password, CancellationToken ct = default);
}
