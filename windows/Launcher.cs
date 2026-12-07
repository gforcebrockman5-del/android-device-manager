using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        string folder = AppDomain.CurrentDomain.BaseDirectory;
        string batch = Path.Combine(folder, "Android_Device_Manager_Universal_1_2.bat");

        try
        {
            if (!File.Exists(batch))
                throw new FileNotFoundException("Place this launcher beside Android_Device_Manager_Universal_1_2.bat.");

            Process.Start(new ProcessStartInfo
            {
                FileName = batch,
                WorkingDirectory = folder,
                UseShellExecute = true
            });
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "Android Device Manager",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }
}
