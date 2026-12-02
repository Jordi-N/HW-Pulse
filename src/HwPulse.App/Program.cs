using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.Windows.AppLifecycle;

namespace HwPulse.App;

// Las ejecuciones visibles muestran el panel existente. Las de bandeja solo arrancan la aplicación.
internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        WinRT.ComWrappersSupport.InitializeComWrappers();

        var startInBackground = args.Contains("--background", StringComparer.OrdinalIgnoreCase);
        var telemetryEnabled = args.Contains("--telemetry", StringComparer.OrdinalIgnoreCase);
        var current = AppInstance.GetCurrent();
        // El acceso de Inicio puede activarse antes de que exista la ventana.
        var ready = new TaskCompletionSource<App>(TaskCreationOptions.RunContinuationsAsynchronously);
        current.Activated += async (_, _) => (await ready.Task.ConfigureAwait(false)).ShowPanelFromAnotherLaunch();

        var main = AppInstance.FindOrRegisterForKey("HwPulse");
        if (!main.IsCurrent)
        {
            if (startInBackground) return;

            // Fuera de este hilo STA: esperar aquí a la redirección lo dejaría bloqueado.
            var activation = current.GetActivatedEventArgs();
            Task.Run(() => main.RedirectActivationToAsync(activation).AsTask()).Wait();
            return;
        }

        Application.Start(initialization =>
        {
            SynchronizationContext.SetSynchronizationContext(new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread()));
            _ = new App(startInBackground, telemetryEnabled, app => ready.SetResult(app));
        });
    }
}
