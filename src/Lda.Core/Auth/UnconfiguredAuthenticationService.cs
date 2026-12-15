namespace Lda.Core.Auth;

public sealed class UnconfiguredAuthenticationService : IAuthenticationService
{
    public bool IsConfigured => false;

    public Task<AuthenticationResult> AuthenticateAsync(string userName, string password, CancellationToken ct = default)
    {
        _ = userName;
        _ = password;
        return Task.FromResult(AuthenticationResult.NotConfigured());
    }
}
