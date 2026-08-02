using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;

class Program {
    static void Main() {
        // Resolve paths relative to this exe's location
        string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
        if (exeDir == null) {
            Console.WriteLine("[ERROR] Cannot determine executable directory.");
            Console.ReadKey();
            return;
        }

        string scriptPath = Path.Combine(exeDir, "LaunchDotaWithTelemetry.ps1");

        if (!File.Exists(scriptPath)) {
            Console.WriteLine("[ERROR] LaunchDotaWithTelemetry.ps1 not found in: " + exeDir);
            Console.WriteLine("\nPlace this exe next to the .ps1 file and try again.");
            Console.ReadKey();
            return;
        }

        // Use ShellExecute (true) so PowerShell inherits the full environment from Steam.
        // Also set WorkingDirectory to the script directory for relative paths.
        var psi = new ProcessStartInfo {
            FileName      = "powershell.exe",
            Arguments     = "-ExecutionPolicy Bypass -NoProfile -WindowStyle Normal -File \"" + scriptPath + "\"",
            WorkingDirectory = exeDir,
            UseShellExecute = true,
        };

        try {
            Process process = Process.Start(psi);
            if (process != null) {
                Console.WriteLine("[INFO] Launched telemetry script. Waiting for it to complete...\n");
                process.WaitForExit();
                Console.WriteLine("\n[INFO] Script exited with code: " + process.ExitCode);
                Console.WriteLine("\nPress any key to close...");
                Console.ReadKey();
            }
        } catch (Exception ex) {
            Console.WriteLine("[ERROR] Failed to launch PowerShell:");
            Console.WriteLine(ex.ToString());
            Console.WriteLine("\nPress any key to continue...");
            Console.ReadKey();
        }
    }
}
