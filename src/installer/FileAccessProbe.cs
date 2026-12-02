using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace PbzInstaller
{
    public static class FileAccessProbe
    {
        private const uint ShareReadWriteDelete = 7;
        private const uint OpenExisting = 3;
        private const uint OpenReparsePoint = 0x00200000;
        private const uint BackupSemantics = 0x02000000;

        [DllImport("kernel32.dll")]
        public static extern uint GetACP();

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(
            string path, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);

        public static int Check(string path, uint access)
        {
            using (SafeFileHandle handle = CreateFile(path, access, ShareReadWriteDelete, IntPtr.Zero,
                OpenExisting, OpenReparsePoint | BackupSemantics, IntPtr.Zero))
            {
                return handle.IsInvalid ? Marshal.GetLastWin32Error() : 0;
            }
        }
    }
}
