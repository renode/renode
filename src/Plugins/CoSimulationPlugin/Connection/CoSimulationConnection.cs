//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Threading;

using Antmicro.Renode.Core;
using Antmicro.Renode.Exceptions;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Peripherals;
using Antmicro.Renode.Peripherals.Bus;
using Antmicro.Renode.Peripherals.CFU;
using Antmicro.Renode.Peripherals.CoSimulated;
using Antmicro.Renode.Peripherals.CPU;
using Antmicro.Renode.Peripherals.Timers;
using Antmicro.Renode.Plugins.CoSimulationPlugin.Connection.Protocols;

using Range = Antmicro.Renode.Core.Range;

namespace Antmicro.Renode.Plugins.CoSimulationPlugin.Connection
{
    public static class CoSimulationConnectionExtensions
    {
        public static void ConnectToCoSimulation(this Emulation _,
                                                 string machineName,
                                                 string name = null,
                                                 ulong frequency = DefaultTimeunitFrequency,
                                                 ulong limitBuffer = DefaultLimitBuffer,
                                                 int timeout = DefaultTimeout,
                                                 int exitTimeout = DefaultExitTimeout,
                                                 string address = null,
                                                 int mainListenPort = 0,
                                                 int asyncListenPort = 0,
                                                 string stdoutFile = null,
                                                 string stderrFile = null,
                                                 string renodeLogLevel = null
                                                 )
        {
            EmulationManager.Instance.CurrentEmulation.TryGetMachine(machineName, out var machine);
            if(machine == null)
            {
                throw new ConstructionException($"Machine {machineName} does not exist.");
            }

            var cosimConnection = new CoSimulationConnection(machine, name, frequency, limitBuffer, timeout, exitTimeout, address, mainListenPort, asyncListenPort, stdoutFile, stderrFile, renodeLogLevel);
        }

        public const ulong DefaultLimitBuffer = 1000000;
        public const long DefaultTimeunitFrequency = 1000000000;
        public const int DefaultTimeout = 3000;
        public const int DefaultExitTimeout = 500;
    }

    public partial class CoSimulationConnection : IHostMachineElement, IConnectable<ICoSimulationConnectible>, IDisposable
    {
        public CoSimulationConnection(IMachine machine,
                string name,
                ulong frequency,
                ulong limitBuffer,
                int timeout,
                int exitTimeout,
                string address,
                int mainListenPort,
                int asyncListenPort,
                string stdoutFile = null,
                string stderrFile = null,
                string renodeLogLevel = null)
        {
            this.machine = machine;
            this.gpioEntries = new List<GPIOEntry>();

            LogLevel logLevel = null;
            if(renodeLogLevel != null && !LogLevel.TryParse(renodeLogLevel, out logLevel))
            {
                throw new ConstructionException($"Unable to parse log level: {renodeLogLevel}");
            }

            RegisterInHostMachine(name);
            cosimConnection = SetupConnection(address, timeout, exitTimeout, frequency, limitBuffer, mainListenPort, asyncListenPort, stdoutFile, stderrFile, logLevel);

            cosimIdxToPeripheral = new Dictionary<int, ICoSimulationConnectible>();
        }

        public void HandleMessage()
        {
            cosimConnection.HandleMessage();
        }

        public void Connect()
        {
            if(cosimConnection.IsConnected)
            {
                this.Log(LogLevel.Warning, "The co-simulated peripheral is already connected.");
                return;
            }
            afterDisconnectRequest.Reset();
            cosimConnection.Connect();
        }

        public void Send(ICoSimulationConnectible connectible, ActionType actionId, ulong offset, ulong value)
        {
            int renodeToCosimIndex = connectible != null ? connectible.RenodeToCosimIndex : ProtocolMessage.NoPeripheralIndex;
            var message = new ProtocolMessage(actionId, offset, value, renodeToCosimIndex);
            if(!cosimConnection.TrySendMessage(message))
            {
                AbortAndLogError($"Failed to send message: {message}");
            }
        }

        public void Respond(ActionType actionId, ulong offset, ulong value, int peripheralIdx)
        {
            if(!cosimConnection.TryRespond(new ProtocolMessage(actionId, offset, value, peripheralIdx)))
            {
                AbortAndLogError("Respond error!");
            }
        }

        public void Reset()
        {
            // We currently have no way to tell the simulation that a particular peripheral is resetting.
            // Reset is treated as a global event.
            if(timer != null)
            {
                timer.Reset();
            }
            Send(null, ActionType.ResetPeripheral, 0, 0);
            afterDisconnectRequest.Reset();
        }

        public void SendGPIO(int number, bool value)
        {
            Write(null, ActionType.Interrupt, number, value ? 1ul : 0ul);
        }

        public void RegisterOnGPIOReceive(Action<int, bool> callback, Range translationRange)
        {
            foreach(var entry in gpioEntries)
            {
                if(entry.Range.Intersects(translationRange))
                {
                    throw new ConfigurationException($"Cannot register cosimulation GPIO receive callback on range [{translationRange.StartAddress}, {translationRange.EndAddress}] - there already is a callback registered on intersecting range [{entry.Range.StartAddress}, {entry.Range.EndAddress}]");
                }
            }
            gpioEntries.Add(new GPIOEntry(translationRange, callback));
        }

        public void UnregisterOnGPIOReceive(Range translationRange)
        {
            gpioEntries.RemoveAll(entry => entry.Range.Equals(translationRange));
        }

        public void Write(ICoSimulationConnectible connectible, ActionType type, long offset, ulong value)
        {
            if(!IsConnected)
            {
                this.Log(LogLevel.Warning, "Cannot write to peripheral. Set SimulationFilePath or connect to a simulator first!");
                return;
            }
            Send(connectible, type, (ulong)offset, value);
            ValidateResponse(Receive());
        }

        public ulong Read(ICoSimulationConnectible connectible, ActionType type, long offset)
        {
            if(!IsConnected)
            {
                this.Log(LogLevel.Warning, "Cannot read from peripheral. Set SimulationFilePath or connect to a simulator first!");
                return 0;
            }
            Send(connectible, type, (ulong)offset, 0);
            var result = Receive();
            ValidateResponse(result);

            return result.Data;
        }

        public void AttachTo(ICoSimulationConnectible peripheral)
        {
            if(cosimIdxToPeripheral.ContainsKey(peripheral.CosimToRenodeIndex))
            {
                throw new RecoverableException($"Failed to add a peripheral to co-simulated connection: Duplicate CosimToRenode index {peripheral.CosimToRenodeIndex}. Make sure all connected peripherals have unique cosimToRenodeIndex and renodeToCosimIndex parameters in platform definition.");
            }
            cosimIdxToPeripheral.Add(peripheral.CosimToRenodeIndex, peripheral);
            peripheral.OnConnectionAttached(this);
        }

        public void DetachFrom(ICoSimulationConnectible peripheral)
        {
            peripheral.OnConnectionDetached(this);
            cosimIdxToPeripheral.Remove(peripheral.CosimToRenodeIndex);
        }

        public void DisconnectAll()
        {
            /* After this operation then only way to use this peripheral is to connect again.
               Most important reason to call it is to make sure we won't block cleaning the emulation until connection timeout */
            if(afterDisconnectRequest.IsSet)
            {
                return;
            }
            afterDisconnectRequest.Set();
            timer?.Reset();
            timer = null;

            cosimConnection?.Abort();
            allTicksProcessedARE?.Set();
        }

        public void Dispose()
        {
            DisconnectAll();
            cosimConnection.Dispose();
        }

        public OnReceiveDelegate OnReceive { get; set; }

        public string SimulationContextLinux
        {
            get => SimulationContext;
            set
            {
                if(RuntimeInfo.IsLinux())
                {
                    SimulationContext = value;
                }
            }
        }

        public string SimulationContextWindows
        {
            get => SimulationContext;
            set
            {
                if(RuntimeInfo.IsWindows())
                {
                    SimulationContext = value;
                }
            }
        }

        public string SimulationContextMacOS
        {
            get => SimulationContext;
            set
            {
                if(RuntimeInfo.IsMacOS())
                {
                    SimulationContext = value;
                }
            }
        }

        public string SimulationContext
        {
            get => cosimConnection.Context;
            set
            {
                cosimConnection.Context = value;
            }
        }

        public string SimulationFilePathLinux
        {
            get => simulationFilePath;
            set
            {
                if(RuntimeInfo.IsLinux())
                {
                    SimulationFilePath = value;
                }
            }
        }

        public string SimulationFilePathWindows
        {
            get => simulationFilePath;
            set
            {
                if(RuntimeInfo.IsWindows())
                {
                    SimulationFilePath = value;
                }
            }
        }

        public string SimulationFilePathMacOS
        {
            get => simulationFilePath;
            set
            {
                if(RuntimeInfo.IsMacOS())
                {
                    SimulationFilePath = value;
                }
            }
        }

        public string SimulationFilePath
        {
            get => simulationFilePath;
            set
            {
                if(String.IsNullOrWhiteSpace(value))
                {
                    return;
                }
                if(!String.IsNullOrWhiteSpace(simulationFilePath))
                {
                    var message = $"Co-simulated peripheral already connected to \"{simulationFilePath}\", cannot change the file name!";
                    this.Log(LogLevel.Error, message);
                    throw new RecoverableException(message);
                }

                if(!String.IsNullOrWhiteSpace(value))
                {
                    cosimConnection.SimulationFilePath = value;
                    simulationFilePath = value;
                    Connect();
                }
            }
        }

        public bool IsConnected => cosimConnection.IsConnected;

        public string ConnectionParameters => (cosimConnection as SocketConnection)?.ConnectionParameters ?? "";

        private void RegisterInHostMachine(string name)
        {
            if(name == null)
            {
                name = "cosimulation_connection";
            }

            var hostMachineElementNames = EmulationManager.Instance.CurrentEmulation.HostMachine.GetNames();

            // Assure the name is unique inside of the HostMachine by appending a number at the end.
            if(hostMachineElementNames.Contains(name))
            {
                var uniqueNo = 0;
                while(hostMachineElementNames.Contains($"{name}{uniqueNo}"))
                {
                    uniqueNo += 1;
                }
                name = $"{name}{uniqueNo}";
            }
            EmulationManager.Instance.CurrentEmulation.HostMachine.AddHostMachineElement(this, name);
        }

        private void HandleGPIO(ProtocolMessage message)
        {
            var gpioNumber = message.Address;
            bool newValue = message.Data != 0;
            foreach(var entry in gpioEntries)
            {
                if(entry.Range.Contains(gpioNumber))
                {
                    // NOTE: Callback is responsible for translating into local interrupt offsets using
                    // the range it registered with - local GPIO number is (gpioNumber - range.StartAddress).
                    entry.Callback((int)gpioNumber, newValue);
                    return;
                }
            }
        }

        private void HandleReceivedMessage(ProtocolMessage message)
        {
            ICoSimulationConnectible connectible = null;
            if(message.PeripheralIndex != ProtocolMessage.NoPeripheralIndex && !cosimIdxToPeripheral.TryGetValue(message.PeripheralIndex, out connectible))
            {
                this.Log(LogLevel.Error, "Received co-simulation message {} to a peripheral with index {}, not registered in Renode. Make sure \"cosimToRenodeIndex\" property is provided in platform definition. Message will be ignored.", message.ActionId, message.PeripheralIndex);
                return;
            }

            if(OnReceive != null)
            {
                foreach(OnReceiveDelegate or in OnReceive.GetInvocationList())
                {
                    if(or(message))
                    {
                        return;
                    }
                }
            }

            // Actions that don't require system bus are handled first because bus lookup logic can fail.
            switch(message.ActionId)
            {
            case ActionType.InvalidAction:
                this.Log(LogLevel.Warning, "Invalid action received");
                return;
            case ActionType.Interrupt:
                HandleGPIO(message);
                return;
            case ActionType.TickClock:
                _ = allTicksProcessedARE.Set();
                return;
            case ActionType.Error:
                AbortAndLogError("Fatal error message received from a co-simulation");
                return;
            case ActionType.GetByte:
            case ActionType.GetWord:
            case ActionType.GetDoubleWord:
            case ActionType.GetQuadWord:
            case ActionType.PushByte:
            case ActionType.PushWord:
            case ActionType.PushDoubleWord:
            case ActionType.PushQuadWord:
                // All handled below after finding bus controller.
                break;
            default:
                this.WarningLog(
                    $"Unhandled message: ActionId = {message.ActionId}; Address: 0x{message.Address:X}; Data: 0x{message.Data:X}"
                );
                return;
            }

            IBusController systemBus;
            // `ICFU` is processed first because it's also an `IPeripheral` but it's registered at `BaseRiscV`
            // instead of a system bus so the bus of its `ConnectedCpu` should be used in this case.
            if(connectible is ICFU cfu)
            {
                systemBus = cfu.ConnectedCpu.Bus;
            }
            else if(!(connectible is IPeripheral peripheral && machine.TryGetBusController(peripheral, out systemBus)))
            {
                if(machine.GetPeripheralsOfType<IBusController>() is var busControllers && busControllers.Count() == 1)
                {
                    systemBus = busControllers.Single();
                }
                else
                {
                    var busControllerNames = Utilities.Misc.PrettyPrintCollection(busControllers, bc => bc.GetName());
                    this.ErrorLog(
                        $"Received {message.ActionId} message but bus controller of '{connectible}' can't be established " +
                        $"and there are multiple bus controllers available: {busControllerNames}, message ignored"
                    );
                    return;
                }
            }

            switch(message.ActionId)
            {
            case ActionType.PushByte:
                this.Log(LogLevel.Noisy, "Writing byte: 0x{0:X} to address: 0x{1:X}", message.Data, message.Address);
                systemBus.WriteByte(message.Address, (byte)message.Data);
                Respond(ActionType.PushConfirmation, 0, 0, message.PeripheralIndex);
                break;
            case ActionType.PushWord:
                this.Log(LogLevel.Noisy, "Writing word: 0x{0:X} to address: 0x{1:X}", message.Data, message.Address);
                systemBus.WriteWord(message.Address, (ushort)message.Data);
                Respond(ActionType.PushConfirmation, 0, 0, message.PeripheralIndex);
                break;
            case ActionType.PushDoubleWord:
                this.Log(LogLevel.Noisy, "Writing double word: 0x{0:X} to address: 0x{1:X}", message.Data, message.Address);
                systemBus.WriteDoubleWord(message.Address, (uint)message.Data);
                Respond(ActionType.PushConfirmation, 0, 0, message.PeripheralIndex);
                break;
            case ActionType.PushQuadWord:
                this.Log(LogLevel.Noisy, "Writing quad word: 0x{0:X} to address: 0x{1:X}", message.Data, message.Address);
                systemBus.WriteQuadWord(message.Address, message.Data);
                Respond(ActionType.PushConfirmation, 0, 0, message.PeripheralIndex);
                break;
            case ActionType.GetByte:
                this.Log(LogLevel.Noisy, "Requested byte from address: 0x{0:X}", message.Address);
                Respond(ActionType.WriteToBus, 0, systemBus.ReadByte(message.Address), message.PeripheralIndex);
                break;
            case ActionType.GetWord:
                this.Log(LogLevel.Noisy, "Requested word from address: 0x{0:X}", message.Address);
                Respond(ActionType.WriteToBus, 0, systemBus.ReadWord(message.Address), message.PeripheralIndex);
                break;
            case ActionType.GetDoubleWord:
                this.Log(LogLevel.Noisy, "Requested double word from address: 0x{0:X}", message.Address);
                Respond(ActionType.WriteToBus, 0, systemBus.ReadDoubleWord(message.Address), message.PeripheralIndex);
                break;
            case ActionType.GetQuadWord:
                this.Log(LogLevel.Noisy, "Requested quad word from address: 0x{0:X}", message.Address);
                Respond(ActionType.WriteToBus, 0, systemBus.ReadQuadWord(message.Address), message.PeripheralIndex);
                break;
            default:
                // All other types should be handled already.
                throw new UnreachableException();
            }
        }

        private void ValidateResponse(ProtocolMessage message)
        {
            if(message.ActionId == ActionType.Error)
            {
                this.Log(LogLevel.Warning, "Operation error reported by the co-simulation!");
            }
        }

        private ICoSimulationConnection SetupConnection(string address, int timeout, int exitTimeout, ulong frequency, ulong limitBuffer, int mainListenPort, int asyncListenPort, string stdoutFile, string stderrFile, LogLevel renodeLogLevel)
        {
            ICoSimulationConnection cosimConnection = null;
            if(address != null)
            {
                cosimConnection = new SocketConnection(this, timeout, exitTimeout, HandleReceivedMessage, address, mainListenPort, asyncListenPort, stdoutFile, stderrFile, renodeLogLevel);
            }
            else
            {
                if(!String.IsNullOrWhiteSpace(stdoutFile) || !String.IsNullOrWhiteSpace(stderrFile))
                {
                    this.Log(LogLevel.Warning, "Ignoring parameters {0} and {1}, they only affect socket-based co-simulation connections",
                        nameof(stdoutFile), nameof(stderrFile));
                }
                cosimConnection = new LibraryConnection(this, timeout, HandleReceivedMessage);
            }

            // Setup time synchronization
            // Frequency 0 means we never sync the time
            if(frequency != 0)
            {
                allTicksProcessedARE = new AutoResetEvent(initialState: false);
                timer = new LimitTimer(machine.ClockSource, frequency, null, LimitTimerName, limitBuffer, enabled: true, eventEnabled: true, autoUpdate: true);
                timer.LimitReached += () =>
                {
                    if(afterDisconnectRequest.IsSet)
                    {
                        return;
                    }
                    if(true != cosimConnection?.TrySendMessage(new ProtocolMessage(ActionType.TickClock, 0, limitBuffer, ProtocolMessage.NoPeripheralIndex)))
                    {
                        AbortAndLogError("Failed to send or didn't receive TickClock action response.");
                    }
                    this.NoisyLog("Tick: TickClock sent, waiting for the verilated peripheral...");
                    if(true != allTicksProcessedARE?.WaitOne(timeout))
                    {
                        AbortAndLogError("Timeout reached while waiting for a tick response.");
                    }
                    this.NoisyLog("Tick: Co-simulation peripheral finished evaluating the model.");
                };
            }

            return cosimConnection;
        }

        private void AbortAndLogError(string message)
        {
            this.Log(LogLevel.Error, message);
            if(!afterDisconnectRequest.IsSet)
            {
                // This method is thread-safe and can be called many times.
                cosimConnection?.Abort();
            }
            // Due to deadlock, we need to abort CPU instead of pausing emulation.
            throw new CpuAbortException();
        }

        private ProtocolMessage Receive()
        {
            if(!cosimConnection.TryReceiveMessage(out var message))
            {
                AbortAndLogError("Receive error!");
            }

            return message;
        }

        private LimitTimer timer;
        private AutoResetEvent allTicksProcessedARE;
        private string simulationFilePath;
        private readonly ManualResetEventSlim afterDisconnectRequest = new ManualResetEventSlim(false);
        private readonly IMachine machine;
        private readonly List<GPIOEntry> gpioEntries;

        private readonly ICoSimulationConnection cosimConnection;

        private readonly Dictionary<int, ICoSimulationConnectible> cosimIdxToPeripheral;

        private const int DefaultTimeout = 3000;
        private const string LimitTimerName = "CoSimulationClock";

        public delegate bool OnReceiveDelegate(ProtocolMessage message);

        private struct GPIOEntry
        {
            public GPIOEntry(Range range, Action<int, bool> callback)
            {
                this.Range = range;
                this.Callback = callback;
            }

            public readonly Range Range;
            public readonly Action<int, bool> Callback;
        };
    }
}
