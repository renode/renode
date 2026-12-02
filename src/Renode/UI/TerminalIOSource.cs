//
// Copyright (c) 2010-2022 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
using System;

using Antmicro.Migrant;
using Antmicro.Renode.Logging;

using AntShell.Helpers;
using AntShell.Terminal;

using TermSharp;
using TermSharp.Vt100;

namespace Antmicro.Renode.UI
{
    [Transient]
    public class TerminalIOSource : IActiveIOSource, IDisposable, ISizeSource
    {
        public TerminalIOSource(Terminal terminal)
        {
            vt100decoder = new TermSharp.Vt100.Decoder(terminal, b => HandleInput(b), new TerminalToRenodeLogger(terminal));
            utfDecoder = new ByteUtf8Decoder(x => ApplicationExtensions.InvokeInUIThread(() => vt100decoder.Feed(x)));
            this.terminal = terminal;
        }

        public void Dispose()
        {
            HandleInput(-1);
        }

        public void Flush()
        {
            // do nothing
        }

        public void Pause()
        {
            // Required by IActiveIOSource interface
        }

        public void Resume()
        {
            // Required by IActiveIOSource interface
        }

        public void Write(byte b)
        {
            BeforeWrite?.Invoke(b);
            utfDecoder.Feed(b);
        }

        public void HandleInput(int b)
        {
            var br = ByteRead;
            if(br != null)
            {
                br(b);
            }
        }

        public event Action Resized { add => terminal.Resized += value; remove => terminal.Resized -= value; }

        public Position Size
        {
            get
            {
                var size = terminal.TerminalSize;
                return new Position(size.X, size.Y);
            }
        }

        public bool IsAnythingAttached { get { return ByteRead != null; } }

        public event Action<int> ByteRead;

        public event Action<byte> BeforeWrite;

        private readonly Terminal terminal;
        private readonly TermSharp.Vt100.Decoder vt100decoder;
        private readonly ByteUtf8Decoder utfDecoder;

        private class TerminalToRenodeLogger : IDecoderLogger
        {
            public TerminalToRenodeLogger(Terminal t)
            {
                terminal = t;
            }

            public void Log(string format, params object[] args)
            {
                Logger.LogAs(terminal, LogLevel.Warning, $"{string.Format(format, args)}");
            }

            private readonly Terminal terminal;
        }
    }
}
