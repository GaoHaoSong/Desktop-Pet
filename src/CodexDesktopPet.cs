using System;
using System.Collections.Generic;
using System.IO;
using Microsoft.Win32;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Forms = System.Windows.Forms;
using Drawing = System.Drawing;

namespace CodexDesktopPet
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            bool selfTest = Array.Exists(args, delegate(string value) { return value == "--self-test"; });
            bool created;
            string mutexName = selfTest ? "Local\\CodexDesktopPetSelfTest" + ProcessId() : "Local\\CodexDesktopPet";
            using (Mutex mutex = new Mutex(true, mutexName, out created))
            {
                if (!created) return 0;
                try
                {
                    PetApplication pet = new PetApplication(selfTest);
                    pet.Run();
                    return 0;
                }
                catch (Exception error)
                {
                    if (selfTest)
                    {
                        Console.Error.WriteLine(error.ToString());
                        return 1;
                    }
                    MessageBox.Show(error.Message, Labels.ErrorTitle, MessageBoxButton.OK, MessageBoxImage.Error);
                    return 1;
                }
            }
        }

        private static string ProcessId()
        {
            return System.Diagnostics.Process.GetCurrentProcess().Id.ToString();
        }
    }

    internal static class Labels
    {
        public const string AppName = "Codex Desktop Pet";
        public const string ErrorTitle = "\u7bee\u7403\u5c0f\u9e2d\u65e0\u6cd5\u542f\u52a8";
        public const string AutomaticWalking = "\u81ea\u52a8\u884c\u8d70";
        public const string AlwaysOnTop = "\u59cb\u7ec8\u7f6e\u9876";
        public const string ClickThrough = "\u9f20\u6807\u7a7f\u900f";
        public const string StartWithWindows = "\u5f00\u673a\u542f\u52a8";
        public const string StartupErrorTitle = "\u5f00\u673a\u542f\u52a8\u8bbe\u7f6e\u5931\u8d25";
        public const string Wave = "\u6325\u624b";
        public const string Jump = "\u8df3\u8dc3";
        public const string Think = "\u601d\u8003";
        public const string Wait = "\u7b49\u5f85";
        public const string Oops = "\u6cae\u4e27";
        public const string Review = "\u68c0\u67e5";
        public const string Size = "\u5927\u5c0f";
        public const string ResetPosition = "\u91cd\u7f6e\u4f4d\u7f6e";
        public const string ShowHide = "\u663e\u793a / \u9690\u85cf";
        public const string Exit = "\u9000\u51fa";

        public static string SizePercent(int percent)
        {
            return percent.ToString() + "%";
        }
    }

    internal sealed class Animation
    {
        public int Row;
        public int[] Frames;
        public int[] Durations;
    }

    internal sealed class PetApplication
    {
        private const int CellWidth = 192;
        private const int CellHeight = 208;
        private const string StartupRegistryPath = "Software\\Microsoft\\Windows\\CurrentVersion\\Run";
        private const string StartupRegistryValueName = "CodexDesktopPet";

        private readonly bool selfTest;
        private readonly string baseDirectory;
        private readonly string appName;
        private readonly Dictionary<string, Animation> animations = new Dictionary<string, Animation>();
        private readonly Random random = new Random();
        private readonly BitmapSource[,] frames = new BitmapSource[11, 8];
        private readonly DispatcherTimer timer = new DispatcherTimer();
        private readonly double walkSpeed;
        private readonly double idleMin;
        private readonly double idleMax;
        private readonly double walkMin;
        private readonly double walkMax;
        private readonly double lookRadius;
        private readonly string executablePath;

        private Application application;
        private Window window;
        private Image petImage;
        private Forms.NotifyIcon notifyIcon;
        private ContextMenu contextMenu;
        private Forms.ToolStripMenuItem trayWalkingItem;
        private Forms.ToolStripMenuItem trayTopmostItem;
        private Forms.ToolStripMenuItem trayClickThroughItem;
        private Forms.ToolStripMenuItem trayStartupItem;
        private readonly List<Forms.ToolStripMenuItem> traySizeItems = new List<Forms.ToolStripMenuItem>();
        private DispatcherTimer selfTestTimer;
        private IntPtr windowHandle;
        private string currentAnimation = "idle";
        private int frameIndex;
        private int animationLoops = -1;
        private int walkDirection = -1;
        private bool walkingEnabled;
        private bool hasLookDirections;
        private bool dragging;
        private double dragLastLeft;
        private double scale;
        private DateTime nextFrameAt;
        private DateTime modeDeadline;
        private DateTime lastTickAt;
        private double jumpBaseTop;

        public PetApplication(bool selfTest)
        {
            this.selfTest = selfTest;
            baseDirectory = AppDomain.CurrentDomain.BaseDirectory;
            executablePath = GetExecutablePath();
            Dictionary<string, object> config = ReadConfig();
            appName = ReadString(config, "name", Labels.AppName);
            scale = ReadNumber(config, "scale", 0.78);
            walkSpeed = ReadNumber(config, "walkSpeed", 72.0);
            idleMin = ReadNumber(config, "idleMinSeconds", 3.0);
            idleMax = ReadNumber(config, "idleMaxSeconds", 7.0);
            walkMin = ReadNumber(config, "walkMinSeconds", 4.0);
            walkMax = ReadNumber(config, "walkMaxSeconds", 9.0);
            lookRadius = ReadNumber(config, "cursorLookRadius", 460.0);
            walkingEnabled = ReadBool(config, "startWalking", true);
            BuildAnimations();
            BuildWindow(LoadAtlas());
            BuildMenus();
            BuildTrayIcon();
        }

        public void Run()
        {
            application = new Application();
            application.ShutdownMode = ShutdownMode.OnMainWindowClose;
            application.MainWindow = window;
            ResetPosition();
            SetAnimation("idle", -1);
            timer.Interval = TimeSpan.FromMilliseconds(20);
            timer.Tick += OnTick;
            timer.Start();

            window.Show();
            if (selfTest)
            {
                window.Opacity = 0.0;
                selfTestTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
                selfTestTimer.Tick += delegate
                {
                    selfTestTimer.Stop();
                    window.Close();
                };
                selfTestTimer.Start();
            }
            application.Run();
        }

        private void BuildAnimations()
        {
            animations["idle"] = new Animation { Row = 0, Frames = new[] { 0, 1, 2, 3, 4, 5 }, Durations = new[] { 280, 110, 110, 140, 140, 320 } };
            animations["right"] = new Animation { Row = 1, Frames = new[] { 0, 1, 2, 3, 4, 5, 6, 7 }, Durations = new[] { 120, 120, 120, 120, 120, 120, 120, 220 } };
            animations["left"] = new Animation { Row = 2, Frames = new[] { 0, 1, 2, 3, 4, 5, 6, 7 }, Durations = new[] { 120, 120, 120, 120, 120, 120, 120, 220 } };
            animations["wave"] = new Animation { Row = 3, Frames = new[] { 0, 1, 2, 3 }, Durations = new[] { 140, 140, 140, 280 } };
            animations["jump"] = new Animation { Row = 4, Frames = new[] { 0, 1, 2, 3, 4 }, Durations = new[] { 140, 140, 140, 140, 280 } };
            animations["failed"] = new Animation { Row = 5, Frames = new[] { 0, 1, 2, 3, 4, 5, 6, 7 }, Durations = new[] { 140, 140, 140, 140, 140, 140, 140, 240 } };
            animations["waiting"] = new Animation { Row = 6, Frames = new[] { 0, 1, 2, 3, 4, 5 }, Durations = new[] { 150, 150, 150, 150, 150, 260 } };
            animations["thinking"] = new Animation { Row = 7, Frames = new[] { 0, 1, 2, 3, 4, 5 }, Durations = new[] { 120, 120, 120, 120, 120, 220 } };
            animations["review"] = new Animation { Row = 8, Frames = new[] { 0, 1, 2, 3, 4, 5 }, Durations = new[] { 150, 150, 150, 150, 150, 280 } };
        }

        private void BuildWindow(BitmapSource atlas)
        {
            hasLookDirections = HasVisiblePixels(atlas, new Int32Rect(0, 9 * CellHeight, 8 * CellWidth, 2 * CellHeight));
            for (int row = 0; row < 11; row++)
            {
                for (int column = 0; column < 8; column++)
                {
                    CroppedBitmap crop = new CroppedBitmap(atlas, new Int32Rect(column * CellWidth, row * CellHeight, CellWidth, CellHeight));
                    crop.Freeze();
                    frames[row, column] = crop;
                }
            }

            window = new Window
            {
                WindowStyle = WindowStyle.None,
                ResizeMode = ResizeMode.NoResize,
                AllowsTransparency = true,
                Background = Brushes.Transparent,
                ShowInTaskbar = false,
                SnapsToDevicePixels = true,
                Focusable = false,
                Topmost = ReadBool(ReadConfig(), "alwaysOnTop", true),
                Title = appName,
                Width = CellWidth * scale,
                Height = CellHeight * scale
            };
            petImage = new Image { Stretch = Stretch.Fill, SnapsToDevicePixels = true };
            RenderOptions.SetBitmapScalingMode(petImage, BitmapScalingMode.NearestNeighbor);
            window.Content = petImage;

            window.SourceInitialized += delegate
            {
                windowHandle = new WindowInteropHelper(window).Handle;
            };
            window.MouseLeftButtonDown += OnMouseLeftButtonDown;
            window.MouseRightButtonUp += delegate { contextMenu.IsOpen = true; };
            window.Closed += OnClosed;
        }

        private static bool HasVisiblePixels(BitmapSource source, Int32Rect area)
        {
            FormatConvertedBitmap converted = new FormatConvertedBitmap(source, PixelFormats.Bgra32, null, 0.0);
            int stride = area.Width * 4;
            byte[] pixels = new byte[stride * area.Height];
            converted.CopyPixels(area, pixels, stride, 0);
            for (int index = 3; index < pixels.Length; index += 4)
            {
                if (pixels[index] != 0) return true;
            }
            return false;
        }

        private void BuildMenus()
        {
            contextMenu = new ContextMenu();
            MenuItem wave = Item(Labels.Wave);
            MenuItem jump = Item(Labels.Jump);
            MenuItem think = Item(Labels.Think);
            MenuItem wait = Item(Labels.Wait);
            MenuItem oops = Item(Labels.Oops);
            MenuItem review = Item(Labels.Review);
            contextMenu.Items.Add(wave);
            contextMenu.Items.Add(jump);
            contextMenu.Items.Add(think);
            contextMenu.Items.Add(wait);
            contextMenu.Items.Add(oops);
            contextMenu.Items.Add(review);
            window.ContextMenu = contextMenu;

            wave.Click += delegate { StartAction("wave", 2); };
            jump.Click += delegate { StartAction("jump", 1); };
            think.Click += delegate { StartAction("thinking", 3); };
            wait.Click += delegate { StartAction("waiting", 2); };
            oops.Click += delegate { StartAction("failed", 1); };
            review.Click += delegate { StartAction("review", 2); };
        }

        private void BuildTrayIcon()
        {
            notifyIcon = new Forms.NotifyIcon
            {
                Text = appName.Length > 63 ? appName.Substring(0, 63) : appName,
                Icon = CreateTrayIcon(frames[0, 0]),
                Visible = true
            };
            Forms.ContextMenuStrip tray = new Forms.ContextMenuStrip();
            Forms.ToolStripMenuItem show = new Forms.ToolStripMenuItem(Labels.ShowHide);
            trayWalkingItem = new Forms.ToolStripMenuItem(Labels.AutomaticWalking) { CheckOnClick = true, Checked = walkingEnabled };
            trayTopmostItem = new Forms.ToolStripMenuItem(Labels.AlwaysOnTop) { CheckOnClick = true, Checked = window.Topmost };
            trayClickThroughItem = new Forms.ToolStripMenuItem(Labels.ClickThrough) { CheckOnClick = true };
            trayStartupItem = new Forms.ToolStripMenuItem(Labels.StartWithWindows) { CheckOnClick = true, Checked = IsStartupEnabled() };
            Forms.ToolStripMenuItem size = new Forms.ToolStripMenuItem(Labels.Size);
            for (int percent = 10; percent <= 100; percent += 10)
            {
                int selectedPercent = percent;
                Forms.ToolStripMenuItem sizeItem = new Forms.ToolStripMenuItem(Labels.SizePercent(selectedPercent)) { CheckOnClick = true };
                sizeItem.Click += delegate { SetScale(selectedPercent / 100.0); };
                size.DropDownItems.Add(sizeItem);
                traySizeItems.Add(sizeItem);
            }
            Forms.ToolStripMenuItem reset = new Forms.ToolStripMenuItem(Labels.ResetPosition);
            Forms.ToolStripMenuItem exit = new Forms.ToolStripMenuItem(Labels.Exit);
            tray.Items.Add(show);
            tray.Items.Add(new Forms.ToolStripSeparator());
            tray.Items.Add(trayWalkingItem);
            tray.Items.Add(trayTopmostItem);
            tray.Items.Add(trayClickThroughItem);
            tray.Items.Add(trayStartupItem);
            tray.Items.Add(new Forms.ToolStripSeparator());
            tray.Items.Add(size);
            tray.Items.Add(reset);
            tray.Items.Add(new Forms.ToolStripSeparator());
            tray.Items.Add(exit);
            notifyIcon.ContextMenuStrip = tray;
            UpdateTraySizeChecks();
            show.Click += delegate { ToggleVisibility(); };
            notifyIcon.DoubleClick += delegate { ToggleVisibility(); };
            trayWalkingItem.Click += delegate { walkingEnabled = trayWalkingItem.Checked; if (!walkingEnabled) StartIdle(); };
            trayTopmostItem.Click += delegate { window.Topmost = trayTopmostItem.Checked; };
            trayClickThroughItem.Click += delegate { SetClickThrough(trayClickThroughItem.Checked); };
            trayStartupItem.Click += OnStartupItemClick;
            reset.Click += delegate { ResetPosition(); };
            exit.Click += delegate { window.Close(); };
        }

        private void OnStartupItemClick(object sender, EventArgs args)
        {
            bool enabled = trayStartupItem.Checked;
            try
            {
                SetStartupEnabled(enabled);
            }
            catch (Exception error)
            {
                trayStartupItem.Checked = !enabled;
                MessageBox.Show(error.Message, Labels.StartupErrorTitle, MessageBoxButton.OK, MessageBoxImage.Error);
            }
        }

        private bool IsStartupEnabled()
        {
            using (RegistryKey key = Registry.CurrentUser.OpenSubKey(StartupRegistryPath, false))
            {
                if (key == null) return false;
                object value = key.GetValue(StartupRegistryValueName);
                return string.Equals(UnquoteStartupPath(value), executablePath, StringComparison.OrdinalIgnoreCase);
            }
        }

        private void SetStartupEnabled(bool enabled)
        {
            if (enabled)
            {
                using (RegistryKey key = Registry.CurrentUser.CreateSubKey(StartupRegistryPath))
                {
                    if (key == null) throw new InvalidOperationException("\u65e0\u6cd5\u6253\u5f00\u5f53\u524d\u7528\u6237\u7684\u542f\u52a8\u9879\u8bbe\u7f6e\u3002");
                    key.SetValue(StartupRegistryValueName, QuoteStartupPath(executablePath), RegistryValueKind.String);
                }
                return;
            }

            using (RegistryKey key = Registry.CurrentUser.OpenSubKey(StartupRegistryPath, true))
            {
                if (key != null) key.DeleteValue(StartupRegistryValueName, false);
            }
        }

        private static string GetExecutablePath()
        {
            string path = System.Diagnostics.Process.GetCurrentProcess().MainModule.FileName;
            if (string.IsNullOrEmpty(path)) path = Assembly.GetExecutingAssembly().Location;
            return Path.GetFullPath(path);
        }

        private static string QuoteStartupPath(string path)
        {
            return "\"" + path.Replace("\"", "\\\"") + "\"";
        }

        private static string UnquoteStartupPath(object value)
        {
            string path = value == null ? string.Empty : Convert.ToString(value).Trim();
            if (path.Length >= 2 && path[0] == '"' && path[path.Length - 1] == '"')
            {
                path = path.Substring(1, path.Length - 2).Replace("\\\"", "\"");
            }
            try { return Path.GetFullPath(path); }
            catch { return path; }
        }

        private static MenuItem Item(string text)
        {
            return new MenuItem { Header = text };
        }

        private static MenuItem CheckItem(string text, bool value)
        {
            return new MenuItem { Header = text, IsCheckable = true, IsChecked = value };
        }

        private void UpdateTraySizeChecks()
        {
            foreach (Forms.ToolStripMenuItem item in traySizeItems)
            {
                string text = item.Text.TrimEnd('%');
                int percent;
                item.Checked = int.TryParse(text, out percent) && Math.Abs(scale - (percent / 100.0)) < 0.001;
            }
        }

        private BitmapSource LoadAtlas()
        {
            string[] candidates =
            {
                Path.Combine(baseDirectory, "spritesheet.png"),
                Path.Combine(baseDirectory, "assets", "spritesheet.png")
            };
            foreach (string path in candidates)
            {
                if (File.Exists(path))
                {
                    try { return LoadBitmap(File.OpenRead(path)); }
                    catch { }
                }
            }
            Stream embedded = Assembly.GetExecutingAssembly().GetManifestResourceStream("CodexDesktopPet.Atlas.png");
            if (embedded == null) throw new FileNotFoundException("The embedded sprite atlas is missing.");
            return LoadBitmap(embedded);
        }

        private static BitmapSource LoadBitmap(Stream stream)
        {
            using (stream)
            {
                BitmapImage bitmap = new BitmapImage();
                bitmap.BeginInit();
                bitmap.CacheOption = BitmapCacheOption.OnLoad;
                bitmap.StreamSource = stream;
                bitmap.EndInit();
                bitmap.Freeze();
                if (bitmap.PixelWidth != 1536 || bitmap.PixelHeight != 2288) throw new InvalidDataException("Sprite atlas must be 1536x2288.");
                return bitmap;
            }
        }

        private Drawing.Icon CreateTrayIcon(BitmapSource source)
        {
            PngBitmapEncoder encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(source));
            using (MemoryStream stream = new MemoryStream())
            {
                encoder.Save(stream);
                stream.Position = 0;
                using (Drawing.Bitmap original = new Drawing.Bitmap(stream))
                using (Drawing.Bitmap small = new Drawing.Bitmap(64, 64))
                using (Drawing.Graphics graphics = Drawing.Graphics.FromImage(small))
                {
                    graphics.Clear(Drawing.Color.Transparent);
                    graphics.DrawImage(original, new Drawing.Rectangle(0, 0, 64, 64), 0, 0, original.Width, original.Height, Drawing.GraphicsUnit.Pixel);
                    IntPtr handle = small.GetHicon();
                    Drawing.Icon icon = (Drawing.Icon)Drawing.Icon.FromHandle(handle).Clone();
                    NativeMethods.DestroyIcon(handle);
                    return icon;
                }
            }
        }

        private void SetAnimation(string name, int loops)
        {
            currentAnimation = name;
            frameIndex = 0;
            animationLoops = loops;
            Animation animation = animations[name];
            SetFrame(animation.Row, animation.Frames[0]);
            nextFrameAt = DateTime.UtcNow.AddMilliseconds(animation.Durations[0]);
            if (name == "jump") jumpBaseTop = window.Top;
        }

        private void SetFrame(int row, int column)
        {
            petImage.Source = frames[row, column];
        }

        private void StartIdle()
        {
            SetAnimation("idle", -1);
            modeDeadline = DateTime.UtcNow.AddSeconds(RandomDuration(idleMin, idleMax));
        }

        private void StartWalk()
        {
            if (!walkingEnabled) { StartIdle(); return; }
            SetAnimation(walkDirection > 0 ? "right" : "left", -1);
            modeDeadline = DateTime.UtcNow.AddSeconds(RandomDuration(walkMin, walkMax));
        }

        private void StartAction(string name, int loops)
        {
            SetAnimation(name, loops);
            modeDeadline = DateTime.MaxValue;
        }

        private double RandomDuration(double minimum, double maximum)
        {
            return minimum + random.NextDouble() * Math.Max(0.1, maximum - minimum);
        }

        private void OnTick(object sender, EventArgs args)
        {
            DateTime now = DateTime.UtcNow;
            double elapsed = Math.Min(0.1, (now - lastTickAt).TotalSeconds);
            lastTickAt = now;
            if (now >= nextFrameAt)
            {
                Animation animation = animations[currentAnimation];
                frameIndex++;
                if (frameIndex >= animation.Frames.Length)
                {
                    if (animationLoops == -1) frameIndex = 0;
                    else if (animationLoops > 1) { animationLoops--; frameIndex = 0; }
                    else { if (currentAnimation == "jump") window.Top = jumpBaseTop; StartIdle(); animation = animations[currentAnimation]; }
                }
                if (currentAnimation == "jump")
                {
                    int[] offsets = { 0, -18, -42, -18, 0 };
                    window.Top = jumpBaseTop + offsets[frameIndex] * scale;
                }
                animation = animations[currentAnimation];
                SetFrame(animation.Row, animation.Frames[frameIndex]);
                nextFrameAt = now.AddMilliseconds(animation.Durations[frameIndex]);
            }

            if (dragging)
            {
                double dragDelta = window.Left - dragLastLeft;
                if (Math.Abs(dragDelta) >= 0.5)
                {
                    walkDirection = dragDelta > 0 ? 1 : -1;
                    string dragAnimation = walkDirection > 0 ? "right" : "left";
                    if (currentAnimation != dragAnimation) SetAnimation(dragAnimation, -1);
                }
                dragLastLeft = window.Left;
            }
            else if (walkingEnabled && (currentAnimation == "right" || currentAnimation == "left"))
            {
                Rect work = SystemParameters.WorkArea;
                window.Left += walkDirection * walkSpeed * elapsed;
                if (window.Left <= work.Left) { window.Left = work.Left; walkDirection = 1; SetAnimation("right", -1); }
                else if (window.Left + window.Width >= work.Right) { window.Left = work.Right - window.Width; walkDirection = -1; SetAnimation("left", -1); }
            }

            if (!dragging && now >= modeDeadline)
            {
                if (currentAnimation == "idle" && walkingEnabled) StartWalk();
                else if (currentAnimation == "left" || currentAnimation == "right") StartIdle();
            }

            if (hasLookDirections && currentAnimation == "idle" && !contextMenu.IsOpen)
            {
                System.Drawing.Point mouse = Forms.Control.MousePosition;
                Point local = window.PointFromScreen(new Point(mouse.X, mouse.Y));
                double dx = local.X - window.Width / 2.0;
                double dy = local.Y - window.Height / 2.0;
                if (Math.Sqrt(dx * dx + dy * dy) <= lookRadius)
                {
                    double angle = Math.Atan2(dx, -dy) * 180.0 / Math.PI;
                    if (angle < 0) angle += 360.0;
                    int index = ((int)Math.Round(angle / 22.5)) % 16;
                    SetFrame(index < 8 ? 9 : 10, index % 8);
                }
            }
        }

        private void OnMouseLeftButtonDown(object sender, MouseButtonEventArgs args)
        {
            if (args.ClickCount >= 2) { StartAction("jump", 1); return; }
            dragging = true;
            dragLastLeft = window.Left;
            try { window.DragMove(); }
            finally
            {
                dragging = false;
                if (!walkingEnabled) StartIdle();
                else modeDeadline = DateTime.UtcNow.AddSeconds(4);
            }
        }

        private void OnClosed(object sender, EventArgs args)
        {
            timer.Stop();
            if (selfTestTimer != null) selfTestTimer.Stop();
            if (notifyIcon != null) { notifyIcon.Visible = false; notifyIcon.Dispose(); }
        }

        private void ToggleVisibility()
        {
            if (window.IsVisible) window.Hide(); else window.Show();
        }

        private void ResetPosition()
        {
            Rect work = SystemParameters.WorkArea;
            window.Left = work.Right - window.Width - 20;
            window.Top = work.Bottom - window.Height - 8;
        }

        private void SetScale(double newScale)
        {
            double center = window.Left + window.Width / 2.0;
            double bottom = window.Top + window.Height;
            scale = newScale;
            window.Width = CellWidth * newScale;
            window.Height = CellHeight * newScale;
            window.Left = center - window.Width / 2.0;
            window.Top = bottom - window.Height;
            UpdateTraySizeChecks();
        }

        private void SetClickThrough(bool enabled)
        {
            if (windowHandle == IntPtr.Zero) return;
            long style = NativeMethods.GetWindowLongPtr(windowHandle, NativeMethods.GWL_EXSTYLE).ToInt64();
            if (enabled) style |= NativeMethods.WS_EX_TRANSPARENT;
            else style &= ~NativeMethods.WS_EX_TRANSPARENT;
            NativeMethods.SetWindowLongPtr(windowHandle, NativeMethods.GWL_EXSTYLE, new IntPtr(style));
        }

        private static Dictionary<string, object> ReadConfig()
        {
            string baseDirectory = AppDomain.CurrentDomain.BaseDirectory;
            string[] candidates =
            {
                Path.Combine(baseDirectory, "pet.config.json"),
                Path.Combine(baseDirectory, "dist", "pet.config.json")
            };
            foreach (string path in candidates)
            {
                if (File.Exists(path))
                {
                    return new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(File.ReadAllText(path));
                }
            }

            Stream embedded = Assembly.GetExecutingAssembly().GetManifestResourceStream("CodexDesktopPet.Config.json");
            if (embedded != null)
            {
                using (embedded)
                using (StreamReader reader = new StreamReader(embedded))
                {
                    return new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(reader.ReadToEnd());
                }
            }
            return new Dictionary<string, object>();
        }

        private static double ReadNumber(Dictionary<string, object> config, string key, double fallback)
        {
            object value;
            if (config.TryGetValue(key, out value)) { try { return Convert.ToDouble(value); } catch { } }
            return fallback;
        }

        private static bool ReadBool(Dictionary<string, object> config, string key, bool fallback)
        {
            object value;
            if (config.TryGetValue(key, out value)) { try { return Convert.ToBoolean(value); } catch { } }
            return fallback;
        }

        private static string ReadString(Dictionary<string, object> config, string key, string fallback)
        {
            object value;
            if (config.TryGetValue(key, out value) && value != null)
            {
                string text = Convert.ToString(value).Trim();
                if (text.Length > 0) return text;
            }
            return fallback;
        }
    }

    internal static class NativeMethods
    {
        public const int GWL_EXSTYLE = -20;
        public const long WS_EX_TRANSPARENT = 0x00000020;

        [DllImport("user32.dll", EntryPoint = "GetWindowLongPtr")]
        public static extern IntPtr GetWindowLongPtr(IntPtr handle, int index);

        [DllImport("user32.dll", EntryPoint = "SetWindowLongPtr")]
        public static extern IntPtr SetWindowLongPtr(IntPtr handle, int index, IntPtr value);

        [DllImport("user32.dll")]
        public static extern bool DestroyIcon(IntPtr handle);
    }
}
