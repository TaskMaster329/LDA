using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;

namespace Lda.Core.Accounts;

/// <summary>
/// Deletes a temporary local account. A network logon (event 4776) keeps the account
/// busy for a short time after the token is closed, and NetUserDel then returns 2231.
/// </summary>
public static class LocalAccountCleanup
{
    public static void Delete(string name)
    {
        if (string.IsNullOrWhiteSpace(name))
            throw new InvalidOperationException("Пустое имя учётки для отката");

        TryUnloadProfile(name);
        var rc = 0;
        for (var attempt = 0; attempt < 16; attempt++)
        {
            rc = NetUserDel(null, name);
            if (rc is 0 or 2221)
                return;
            if (rc is not (2231 or 5))
                break;
            Thread.Sleep(250);
            TryUnloadProfile(name);
        }

        throw new InvalidOperationException($"NetUserDel={rc}. Учётка {name} не удалена: сессия логона ещё держит её.");
    }

    private static void TryUnloadProfile(string name)
    {
        try
        {
            if (!TrySid(name, out var sid) || string.IsNullOrEmpty(sid))
                return;
            var current = WindowsIdentity.GetCurrent().User?.Value;
            if (string.Equals(sid, current, StringComparison.OrdinalIgnoreCase))
                return;
            EnablePrivilege("SeBackupPrivilege");
            EnablePrivilege("SeRestorePrivilege");
            RegUnLoadKey(HkeyUsers, sid);
        }
        catch
        {
            // The hive is often not loaded. Deletion still retries.
        }
    }

    private static bool TrySid(string name, out string sid)
    {
        sid = "";
        var sidBytes = new byte[256];
        var sidLen = sidBytes.Length;
        var domain = new StringBuilder(256);
        var domainLen = domain.Capacity;
        if (!LookupAccountName(null, name, sidBytes, ref sidLen, domain, ref domainLen, out _))
            return false;
        if (sidLen < sidBytes.Length)
            Array.Resize(ref sidBytes, sidLen);
        if (!ConvertSidToStringSid(sidBytes, out var str) || str == IntPtr.Zero)
            return false;
        try
        {
            sid = Marshal.PtrToStringUni(str) ?? "";
            return sid.Length > 0;
        }
        finally
        {
            LocalFree(str);
        }
    }

    private static void EnablePrivilege(string privilege)
    {
        if (!OpenProcessToken(ProcessToken(), 0x28, out var token))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        try
        {
            if (!LookupPrivilegeValue(null, privilege, out var luid))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            var tp = new TOKEN_PRIVILEGES { Count = 1, Luid = luid, Attr = 0x2 };
            if (!AdjustTokenPrivileges(token, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero))
                throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        finally
        {
            CloseHandle(token);
        }
    }

    private static IntPtr ProcessToken() => System.Diagnostics.Process.GetCurrentProcess().Handle;

    private static readonly IntPtr HkeyUsers = new(unchecked((int)0x80000003));

    [DllImport("netapi32.dll", CharSet = CharSet.Unicode)]
    private static extern int NetUserDel(string? server, string user);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool LookupAccountName(string? system, string account, byte[] sid, ref int sidSize,
        StringBuilder domain, ref int domainSize, out int use);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool ConvertSidToStringSid(byte[] sid, out IntPtr str);

    [DllImport("kernel32.dll")]
    private static extern IntPtr LocalFree(IntPtr mem);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern int RegUnLoadKey(IntPtr hKey, string subKey);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool LookupPrivilegeValue(string? system, string name, out long luid);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TOKEN_PRIVILEGES newState,
        int len, IntPtr prev, IntPtr retLen);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr handle);

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    private struct TOKEN_PRIVILEGES
    {
        public int Count;
        public long Luid;
        public int Attr;
    }
}
