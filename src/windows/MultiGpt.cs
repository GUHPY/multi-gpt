// Windows interop for multi-gpt. Loaded with Add-Type (C# 5, no dependencies).
//   Window   tag a window with an AppUserModelID so the taskbar gives it its own button
//   Shortcut stamp the same AppUserModelID on a .lnk
//   Icon     compose a colored rounded badge with the installed white ChatGPT glyph into a multi-size .ico
//   Package  tell whether we run inside an MSIX package context
//   UserPath read and write the user's PATH without expanding %VARIABLES%
using Microsoft.Win32;
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

namespace MultiGpt {
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    public struct PropertyKey {
        public Guid FormatId; public uint PropertyId;
        public PropertyKey(Guid formatId, uint propertyId) { FormatId = formatId; PropertyId = propertyId; }
    }

    [StructLayout(LayoutKind.Explicit)]
    public struct PropVariant {
        [FieldOffset(0)] public ushort Type;
        [FieldOffset(8)] public IntPtr Value;
        [FieldOffset(16)] public IntPtr Reserved;
    }

    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IPropertyStore {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int GetAt(uint index, out PropertyKey key);
        [PreserveSig] int GetValue(ref PropertyKey key, out PropVariant value);
        [PreserveSig] int SetValue(ref PropertyKey key, ref PropVariant value);
        [PreserveSig] int Commit();
    }

    [ComImport, Guid("0000010b-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IPersistFile {
        void GetClassID(out Guid classId);
        [PreserveSig] int IsDirty();
        void Load([MarshalAs(UnmanagedType.LPWStr)] string file, uint mode);
        void Save([MarshalAs(UnmanagedType.LPWStr)] string file, bool remember);
        void SaveCompleted([MarshalAs(UnmanagedType.LPWStr)] string file);
        void GetCurFile([MarshalAs(UnmanagedType.LPWStr)] out string file);
    }

    [ComImport, Guid("00021401-0000-0000-C000-000000000046")] class ShellLink { }

    [ComImport, Guid("56FDF342-FD6D-11d0-958A-006097C9A090"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ITaskbarList {
        void HrInit(); void AddTab(IntPtr hwnd); void DeleteTab(IntPtr hwnd); void ActivateTab(IntPtr hwnd); void SetActiveAlt(IntPtr hwnd);
    }
    [ComImport, Guid("56FDF344-FD6D-11d0-958A-006097C9A090")] class TaskbarList { }

    static class AppUserModel {
        static readonly Guid Format = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
        public const uint RelaunchCommand = 2, RelaunchIconResource = 3, RelaunchDisplayName = 4, Id = 5;
        const ushort VT_LPWSTR = 31;

        [DllImport("ole32.dll")] static extern int PropVariantClear(ref PropVariant value);

        public static void Set(IPropertyStore store, uint property, string text) {
            var key = new PropertyKey(Format, property);
            var value = new PropVariant { Type = VT_LPWSTR, Value = Marshal.StringToCoTaskMemUni(text) };
            int hr = store.SetValue(ref key, ref value);
            PropVariantClear(ref value);
            Marshal.ThrowExceptionForHR(hr);
        }

        public static string Get(IPropertyStore store, uint property) {
            var key = new PropertyKey(Format, property);
            PropVariant value;
            if (store.GetValue(ref key, out value) != 0) return null;
            string text = value.Type == VT_LPWSTR ? Marshal.PtrToStringUni(value.Value) : null;
            PropVariantClear(ref value);
            return text;
        }
    }

    public static class Window {
        const uint GW_OWNER = 4, WM_SETICON = 0x80, WM_CLOSE = 0x10, SMTO_ABORTIFHUNG = 2;
        const uint IMAGE_ICON = 1, LR_LOADFROMFILE = 0x10;
        const int GWL_EXSTYLE = -20, WS_EX_TOOLWINDOW = 0x80, ICON_SMALL = 0, ICON_BIG = 1;

        delegate bool EnumWindowsProc(IntPtr hwnd, IntPtr lParam);
        [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint processId);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
        [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr hwnd, uint relation);
        [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr hwnd, int index);
        [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint message, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr LoadImage(IntPtr instance, string name, uint type, int width, int height, uint flags);
        [DllImport("shell32.dll")] static extern int SHGetPropertyStoreForWindow(IntPtr hwnd, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);

        static IntPtr smallIcon, bigIcon;

        public static IntPtr[] Of(uint[] processIds) {
            var wanted = new HashSet<uint>(processIds);
            var found = new List<IntPtr>();
            EnumWindows(delegate (IntPtr hwnd, IntPtr lParam) {
                uint pid; GetWindowThreadProcessId(hwnd, out pid);
                if (wanted.Contains(pid) && IsWindowVisible(hwnd) && GetWindow(hwnd, GW_OWNER) == IntPtr.Zero
                    && (GetWindowLong(hwnd, GWL_EXSTYLE) & WS_EX_TOOLWINDOW) == 0) found.Add(hwnd);
                return true;
            }, IntPtr.Zero);
            return found.ToArray();
        }

        static IPropertyStore Store(IntPtr hwnd) {
            Guid iid = typeof(IPropertyStore).GUID;
            IPropertyStore store;
            Marshal.ThrowExceptionForHR(SHGetPropertyStoreForWindow(hwnd, ref iid, out store));
            return store;
        }

        public static string GetId(IntPtr hwnd) {
            IPropertyStore store = Store(hwnd);
            try { return AppUserModel.Get(store, AppUserModel.Id); } finally { Marshal.ReleaseComObject(store); }
        }

        public static void Tag(IntPtr hwnd, string id, string relaunchCommand, string displayName, string icon) {
            IPropertyStore store = Store(hwnd);
            try {
                AppUserModel.Set(store, AppUserModel.RelaunchCommand, relaunchCommand);
                AppUserModel.Set(store, AppUserModel.RelaunchIconResource, icon + ",0");
                AppUserModel.Set(store, AppUserModel.RelaunchDisplayName, displayName);
                AppUserModel.Set(store, AppUserModel.Id, id);
            } finally { Marshal.ReleaseComObject(store); }
            SetIcon(hwnd, icon);
            var taskbar = (ITaskbarList)new TaskbarList();
            try { taskbar.HrInit(); taskbar.DeleteTab(hwnd); taskbar.AddTab(hwnd); } finally { Marshal.ReleaseComObject(taskbar); }
        }

        static void SetIcon(IntPtr hwnd, string icoPath) {
            if (!File.Exists(icoPath)) return;
            if (smallIcon == IntPtr.Zero) smallIcon = LoadImage(IntPtr.Zero, icoPath, IMAGE_ICON, 16, 16, LR_LOADFROMFILE);
            if (bigIcon == IntPtr.Zero) bigIcon = LoadImage(IntPtr.Zero, icoPath, IMAGE_ICON, 32, 32, LR_LOADFROMFILE);
            IntPtr ignored;
            if (smallIcon != IntPtr.Zero) SendMessageTimeout(hwnd, WM_SETICON, (IntPtr)ICON_SMALL, smallIcon, SMTO_ABORTIFHUNG, 1000, out ignored);
            if (bigIcon != IntPtr.Zero) SendMessageTimeout(hwnd, WM_SETICON, (IntPtr)ICON_BIG, bigIcon, SMTO_ABORTIFHUNG, 1000, out ignored);
        }
    }

    public static class Shortcut {
        const uint STGM_READ = 0, STGM_READWRITE = 2;

        public static void SetId(string lnkPath, string id) {
            object link = new ShellLink();
            try {
                ((IPersistFile)link).Load(lnkPath, STGM_READWRITE);
                var store = (IPropertyStore)link;
                AppUserModel.Set(store, AppUserModel.Id, id);
                Marshal.ThrowExceptionForHR(store.Commit());
                ((IPersistFile)link).Save(lnkPath, true);
            } finally { Marshal.ReleaseComObject(link); }
        }

        public static string GetId(string lnkPath) {
            object link = new ShellLink();
            try {
                ((IPersistFile)link).Load(lnkPath, STGM_READ);
                return AppUserModel.Get((IPropertyStore)link, AppUserModel.Id);
            } finally { Marshal.ReleaseComObject(link); }
        }
    }

    public static class Icon {
        static readonly int[] Sizes = new int[] { 16, 24, 32, 48, 64, 128, 256 };

        // Draws a rounded-square badge in the chosen hex color with the official white ChatGPT glyph centered on top.
        public static Bitmap RenderBadge(string glyphPngPath, Color bgColor) {
            const int size = 256;
            const int margin = 12;
            const int radius = 52;
            var bmp = new Bitmap(size, size, PixelFormat.Format32bppArgb);
            using (var g = Graphics.FromImage(bmp)) {
                g.SmoothingMode = SmoothingMode.HighQuality;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.Clear(Color.Transparent);

                int d = size - 2 * margin;
                using (var path = new GraphicsPath()) {
                    int r2 = radius * 2;
                    path.AddArc(margin, margin, r2, r2, 180, 90);
                    path.AddArc(margin + d - r2, margin, r2, r2, 270, 90);
                    path.AddArc(margin + d - r2, margin + d - r2, r2, r2, 0, 90);
                    path.AddArc(margin, margin + d - r2, r2, r2, 90, 90);
                    path.CloseFigure();
                    using (var brush = new SolidBrush(bgColor)) {
                        g.FillPath(brush, path);
                    }
                }

                using (var glyph = Image.FromFile(glyphPngPath)) {
                    int pad = 26;
                    g.DrawImage(glyph, new Rectangle(pad, pad, size - 2 * pad, size - 2 * pad));
                }
            }
            return bmp;
        }

        public static void SaveIco(Bitmap source, string path) {
            var pngs = new List<byte[]>();
            foreach (int s in Sizes) {
                using (var resized = new Bitmap(s, s, PixelFormat.Format32bppArgb))
                using (var g = Graphics.FromImage(resized))
                using (var ms = new MemoryStream()) {
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.SmoothingMode = SmoothingMode.HighQuality;
                    g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    g.DrawImage(source, 0, 0, s, s);
                    resized.Save(ms, ImageFormat.Png);
                    pngs.Add(ms.ToArray());
                }
            }
            using (var fs = new FileStream(path, FileMode.Create, FileAccess.Write))
            using (var bw = new BinaryWriter(fs)) {
                bw.Write((ushort)0);
                bw.Write((ushort)1);
                bw.Write((ushort)Sizes.Length);
                int offset = 6 + 16 * Sizes.Length;
                for (int i = 0; i < Sizes.Length; i++) {
                    int s = Sizes[i];
                    bw.Write((byte)(s >= 256 ? 0 : s));
                    bw.Write((byte)(s >= 256 ? 0 : s));
                    bw.Write((byte)0);
                    bw.Write((byte)0);
                    bw.Write((ushort)1);
                    bw.Write((ushort)32);
                    bw.Write(pngs[i].Length);
                    bw.Write(offset);
                    offset += pngs[i].Length;
                }
                foreach (byte[] data in pngs) bw.Write(data);
            }
        }
    }

    public static class Package {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        static extern int GetCurrentPackageFullName(ref uint length, char[] name);

        public static bool IsPackaged() {
            uint length = 0;
            return GetCurrentPackageFullName(ref length, null) != 15700; // APPMODEL_ERROR_NO_PACKAGE
        }
    }

    public static class UserPath {
        const string SubKey = "Environment";
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr wParam, string lParam, uint flags, uint timeout, out IntPtr result);

        public static string[] Get() {
            using (var key = Registry.CurrentUser.OpenSubKey(SubKey, false)) {
                if (key == null) return new string[0];
                string raw = key.GetValue("Path", "", RegistryValueOptions.DoNotExpandEnvironmentNames) as string;
                if (string.IsNullOrEmpty(raw)) return new string[0];
                return raw.Split(new char[] { ';' }, StringSplitOptions.RemoveEmptyEntries);
            }
        }

        public static void Set(string[] entries) {
            using (var key = Registry.CurrentUser.CreateSubKey(SubKey)) {
                key.SetValue("Path", string.Join(";", entries), RegistryValueKind.ExpandString);
            }
            IntPtr ignored;
            SendMessageTimeout(new IntPtr(0xFFFF), 0x001A, IntPtr.Zero, "Environment", 2, 2000, out ignored);
        }
    }
}
