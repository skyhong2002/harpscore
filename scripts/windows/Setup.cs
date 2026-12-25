using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Windows.Forms;

class Setup {
    [STAThread]
    static int Main(string[] args) {
        bool silent = Array.IndexOf(args, "/quiet") >= 0;
        string temp = Path.Combine(Path.GetTempPath(), "HarpScore-" + Guid.NewGuid());
        try {
            if (!Environment.Is64BitOperatingSystem) throw new Exception("Windows x64 required.");
            if (Process.GetProcessesByName("MuseScore4").Length > 0)
                throw new Exception("請先儲存並結束 MuseScore，再重新執行安裝。\nPlease save and exit MuseScore first.");
            if (silent) Install(temp);
            else {
                var progress = new Form { Text = "正在安裝 HarpScore 音色庫…", Width = 380, Height = 80,
                    StartPosition = FormStartPosition.CenterScreen, ControlBox = false, FormBorderStyle = FormBorderStyle.FixedDialog };
                progress.Controls.Add(new ProgressBar { Style = ProgressBarStyle.Marquee, Dock = DockStyle.Fill });
                var worker = new System.ComponentModel.BackgroundWorker();
                Exception failure = null;
                worker.DoWork += (sender, e) => Install(temp);
                worker.RunWorkerCompleted += (sender, e) => { failure = e.Error; progress.Close(); };
                progress.Shown += (sender, e) => worker.RunWorkerAsync();
                Application.Run(progress);
                if (failure != null) throw failure;
            }
            if (!silent) MessageBox.Show("HarpScore 音色庫已安裝。請開啟 MuseScore 4.7。\nPlugins → Composing/arranging tools → HarpScore: Sound Library", "HarpScore");
            return 0;
        } catch (Exception e) {
            if (silent) Console.Error.WriteLine(e.Message);
            else MessageBox.Show(e.Message, "HarpScore", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        } finally {
            if (Directory.Exists(temp)) Directory.Delete(temp, true);
        }
    }
    static void Install(string temp) {
        Directory.CreateDirectory(temp);
        using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload"))
        using (var zip = new ZipArchive(stream)) zip.ExtractToDirectory(temp);
        var info = new ProcessStartInfo(Path.Combine(temp, @"harpscore\runtime\python.exe"), "-I -X utf8 install.py");
        info.WorkingDirectory = temp;
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.RedirectStandardError = true;
        using (var p = Process.Start(info)) {
            var error = p.StandardError.ReadToEnd();
            p.WaitForExit();
            if (p.ExitCode != 0) throw new Exception(error);
        }
    }
}
