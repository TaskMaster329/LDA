namespace Lda.Core.Auth;

public enum AuthenticationStatus
{
    Success,
    InvalidCredentials,
    NotConfigured,
    Failed
}

public sealed class AuthenticationResult
{
    public AuthenticationStatus Status { get; init; }
    public string Message { get; init; } = "";
    public string? UserName { get; init; }

    public static AuthenticationResult NotConfigured() => new()
    {
        Status = AuthenticationStatus.NotConfigured,
        Message = "Поставщик учётных записей не подключён. Вход не выполнен."
    };
}
