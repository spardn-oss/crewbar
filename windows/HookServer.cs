using System;
using System.IO;
using System.Net;
using System.Text;
using System.Text.Json.Nodes;
using System.Threading.Tasks;

namespace CrewBar;

/// Claude Code hooks reach CrewBar through Windows' own curl.exe posting the hook JSON to
/// http://localhost:47862/hook (and the status line to /status). Only this computer can connect.
public sealed class HookServer
{
    public const int Port = 47862;
    public static string Url(string path) => $"http://localhost:{Port}/{path}";
    readonly HttpListener listener = new();
    readonly Action<string, JsonObject> onMessage;

    public HookServer(Action<string, JsonObject> onMessage)
    {
        this.onMessage = onMessage;
        listener.Prefixes.Add($"http://localhost:{Port}/");   // localhost needs no admin rights
    }

    /// False when the port is taken (another CrewBar in another Windows session).
    public bool Start()
    {
        try { listener.Start(); } catch (HttpListenerException) { return false; }
        Task.Run(async () =>
        {
            while (listener.IsListening)
            {
                HttpListenerContext ctx;
                try { ctx = await listener.GetContextAsync(); }
                catch (Exception) when (listener.IsListening) { continue; }
                catch (Exception) { return; }
                try
                {
                    // Only our own curl hook gets in: it sends this header; a web page can't without a
                    // CORS preflight, and browsers always send Origin.
                    var r = ctx.Request;
                    if (r.Headers["X-CrewBar"] != "1" || r.Headers["Origin"] != null || r.ContentLength64 > 1_000_000)
                    { ctx.Response.StatusCode = 403; ctx.Response.Close(); continue; }
                    using var reader = new StreamReader(ctx.Request.InputStream, Encoding.UTF8);
                    var body = await reader.ReadToEndAsync();
                    if (body.Length < 1_000_000 && JsonNode.Parse(body) is JsonObject o)
                        onMessage(ctx.Request.Url?.AbsolutePath.Trim('/') ?? "", o);
                }
                catch (Exception) { /* a bad payload never stops the bar */ }
                try { ctx.Response.StatusCode = 200; ctx.Response.Close(); } catch (Exception) { }
            }
        });
        return true;
    }
}
