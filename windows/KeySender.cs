using System;
using System.Runtime.InteropServices;

namespace CrewBar;

/// Types into the window in front (the terminal running Claude). The strip never takes focus,
/// so a click on it leaves the terminal in front.
public static class KeySender
{
    [StructLayout(LayoutKind.Sequential)]
    struct INPUT { public uint type; public KEYBDINPUT ki; public long pad; }
    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr extra; }
    [DllImport("user32.dll", SetLastError = true)]
    static extern uint SendInput(uint n, INPUT[] inputs, int size);

    const uint KEYUP = 0x2, UNICODE = 0x4;
    public const ushort Return = 0x0D, Escape = 0x1B;

    static INPUT Key(ushort vk, ushort scan, uint flags) =>
        new() { type = 1, ki = new KEYBDINPUT { wVk = vk, wScan = scan, dwFlags = flags } };

    public static void Tap(ushort vk) =>
        SendInput(2, new[] { Key(vk, 0, 0), Key(vk, 0, KEYUP) }, Marshal.SizeOf<INPUT>());

    public static void Type(string text, bool pressReturn = false)
    {
        foreach (var ch in text)
            SendInput(2, new[] { Key(0, ch, UNICODE), Key(0, ch, UNICODE | KEYUP) }, Marshal.SizeOf<INPUT>());
        if (pressReturn) Tap(Return);
    }
}
