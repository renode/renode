//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;
using System.Threading;

using Antmicro.Renode.Core;
using Antmicro.Renode.Debugging;
using Antmicro.Renode.Exceptions;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Peripherals.Bus;
using Antmicro.Renode.Peripherals.CPU;
using Antmicro.Renode.Peripherals.Timers;
using Antmicro.Renode.Time;
using Antmicro.Renode.Utilities;

using Range = Antmicro.Renode.Core.Range;

namespace Antmicro.Renode.Peripherals.SystemC
{
    public unsafe partial class SystemCPeripheral : BasicBusPeripheral, IQuadWordPeripheral, IDoubleWordPeripheral, IWordPeripheral, IBytePeripheral, IMultibyteWritePeripheral, INumberedGPIOOutput, IGPIOReceiver, IDirectAccessPeripheral, IHasBusRegistrationConstraints
    {
        public SystemCPeripheral(
                IMachine machine,
                string address = "127.0.0.1",
                int port = 0,
                int timeSyncPeriodUS = 1000,
                bool disableTimeoutCheck = false
        ) : base(machine)
        {
            this.address = address;
            this.requestedPort = port;
            this.machine = machine;
            this.timeSyncPeriodUS = timeSyncPeriodUS;
            this.disableTimeoutCheck = disableTimeoutCheck;

            directAccessPeripherals = new Dictionary<int, IDirectAccessPeripheral>();

            messageLock = new object();

            backwardThread = new Thread(BackwardConnectionLoop)
            {
                IsBackground = true,
                Name = "SystemC.BackwardThread"
            };

            var innerConnections = new Dictionary<int, IGPIO>();
            for(int i = 0; i < NumberOfGPIOPins; i++)
            {
                innerConnections[i] = new GPIO();
            }
            Connections = new ReadOnlyDictionary<int, IGPIO>(innerConnections);

            // Timer unit is microseconds
            var timerName = "RenodeSystemCTimesyncTimer";
            var timesyncFrequency = 1000000UL;
            var timesyncLimit = (ulong)timeSyncPeriodUS;

            timesyncTimer = new LimitTimer(machine.ClockSource, timesyncFrequency, this, timerName, limit: timesyncLimit, enabled: false, eventEnabled: true, autoUpdate: true);
        }

        public byte[] ReadBytes(long offset, int count, IPeripheral context = null)
        {
            var result = new byte[count];
            for(var i = 0; i < count; i++)
            {
                result[i] = ReadByte(offset + i);
            }
            return result;
        }

        public void WriteBytes(long offset, byte[] bytes, int startingIndex, int count, IPeripheral context = null)
        {
            if(bytes.Length < startingIndex + count)
            {
                throw new RecoverableException($"Bytes array needs to have at least {startingIndex + count} elements");
            }

            for(var i = 0; i < count; i++)
            {
                WriteByte(offset + i, bytes[startingIndex + i]);
            }
        }

        public ulong ReadQuadWord(long offset)
        {
            return Read(8, offset);
        }

        public void WriteRegister(byte dataLength, long offset, ulong value, byte connectionIndex = 0)
        {
            WriteInternal(RenodeAction.WriteRegister, dataLength, offset, value, connectionIndex, out _);
        }

        public override void Reset()
        {
            var request = new RenodeMessage(RenodeAction.Reset, 0, 0, 0, 0, 0);
            SendRequest(request, out var response);
        }

        public void OnGPIO(int number, bool value)
        {
            SendGpioUpdate(number, value, 0);
        }

        public void WriteDirect(byte dataLength, long offset, ulong value, byte connectionIndex)
        {
            Write(dataLength, offset, value, connectionIndex, skipDmi: true);
        }

        public ulong ReadDirect(byte dataLength, long offset, byte connectionIndex)
        {
            return Read(dataLength, offset, connectionIndex, skipDmi: true);
        }

        public ulong ReadRegister(byte dataLength, long offset, byte connectionIndex = 0)
        {
            return ReadInternal(RenodeAction.ReadRegister, dataLength, offset, connectionIndex, out _);
        }

        public byte ReadByte(long offset)
        {
            return (byte)Read(1, offset);
        }

        public void WriteWord(long offset, ushort value)
        {
            Write(2, offset, value);
        }

        public ushort ReadWord(long offset)
        {
            return (ushort)Read(2, offset);
        }

        public void WriteDoubleWord(long offset, uint value)
        {
            Write(4, offset, value);
        }

        public uint ReadDoubleWord(long offset)
        {
            return (uint)Read(4, offset);
        }

        public void WriteQuadWord(long offset, ulong value)
        {
            Write(8, offset, value);
        }

        public void WriteByte(long offset, byte value)
        {
            Write(1, offset, value);
        }

        public void ValidateRegistrationPoint(BusRangeRegistration registrationPoint, IPeripheral context)
        {
            if(context is ICPU initiatorCpu)
            {
                AddInitiator(initiatorCpu);
            }

            if(context is not ICPUWithMMU cpuWithMmu)
            {
                return;
            }

            var pageSize = cpuWithMmu.PageSize;
            if(registrationPoint.Range.StartAddress % pageSize == registrationPoint.Offset % pageSize)
            {
                return;
            }

            throw new RegistrationException(
                $"SystemC peripheral registration at 0x{registrationPoint.Range.StartAddress:X} with offset 0x{registrationPoint.Offset:X} " +
                $"is not aligned to the guest page size 0x{pageSize:X}."
            );
        }

        public void AddDirectConnection(byte connectionIndex, IDirectAccessPeripheral target)
        {
            if(directAccessPeripherals.ContainsKey(connectionIndex))
            {
                this.Log(LogLevel.Error, "Failed to add Direct Connection #{0} - connection with this index is already present", connectionIndex);
                return;
            }

            directAccessPeripherals.Add(connectionIndex, target);
        }

        public IReadOnlyDictionary<int, IGPIO> Connections { get; }

        public bool DisableNativeDmi
        {
            get => disableNativeDmi;
            set
            {
                if(disableNativeDmi == value)
                {
                    return;
                }
                disableNativeDmi = value;
                if(!value)
                {
                    // Nothing to do on DMI disabled -> enabled transition.
                    return;
                }
                InvalidateAllDmiRegions();
            }
        }

        public bool DisableDebugAccess { get; set; }

        public bool MapMemoryOnReadOrWriteOnlyDmiGrant { get; set; }

        // NumberOfGPIOPins must be equal to renode_bridge.h:NUM_GPIO
        public const int NumberOfGPIOPins = 4098;

        // Registers the CPU as an initiator. Can be called before the peripheral is registered on the bus
        // (e.g. from a constructor), so that per-initiator state (e.g. a deferred halt) is available early.
        // Adding the same CPU again is a no-op.
        protected void AddInitiator(ICPU cpu)
        {
            var initiatorId = cpu.MultiprocessingId;
            lock(initiators)
            {
                if(initiators.TryGetValue(initiatorId, out var initiator))
                {
                    if(initiator.Cpu != cpu)
                    {
                        throw new RecoverableException($"CPUs {GetCpuDescription(initiator.Cpu)} and {GetCpuDescription(cpu)} share the multiprocessing id {initiatorId}; initiators must be uniquely identifiable");
                    }
                    return;
                }

                initiators[initiatorId] = new Initiator(cpu);
            }
        }

        protected void SetDeferredHalt(ICPU cpu, bool value)
        {
            this.NoisyLog("Initiator {0}: Setting deferred halt to {1}", GetCpuDescription(cpu), value);
            if(cpu.IsHalted && value)
            {
                this.DebugLog("Reset signal asserted, but {0} is already halted", GetCpuDescription(cpu));
                return;
            }

            var initiatorId = cpu.MultiprocessingId;
            lock(initiators)
            {
                if(!initiators.ContainsKey(initiatorId))
                {
                    throw new RecoverableException($"Trying to set a deferred halt on an unknown initiator: {GetCpuDescription(cpu)}");
                }
                initiators[initiatorId].DeferredHalt = value;
            }
        }

        protected void SendGpioUpdate(int number, bool value, uint initiatorId)
        {
            // When GPIO connections are initialized, OnGPIO is called with
            // false value. The transport is not yet initialized in that case. We
            // can safely return, no special initialization is required.
            if(!connectionActive)
            {
                return;
            }
            this.NoisyLog("Renode-triggered GPIO {0}, value {1}", number, value);

            var payload = value ? 1UL : 0UL;
            var request = new RenodeMessage(RenodeAction.GPIOWrite, 0, 0, initiatorId, (ulong)number, payload);
            SendRequest(request, out var _);
        }

        protected virtual void HandleGpioWrite(int number, bool value, uint initiatorId)
        {
            Connections[number].Set(value);
        }

        protected readonly IMachine machine;

        private static string GetCpuDescription(ICPU cpu)
        {
            return cpu.TryGetMachine(out var _)
                ? cpu.GetName()
                : $"{cpu.GetType().Name} with multiprocessing id {cpu.MultiprocessingId}";
        }

        private static BusAccessError TlmStatusErrorToBusAccessError(TlmStatus tlmStatus)
        {
            switch(tlmStatus)
            {
            case TlmStatus.Ok:
                throw new ArgumentException("TLM ok is not an error");
            case TlmStatus.Incomplete:
                throw new ArgumentException("Incomplete TLM transaction");
            case TlmStatus.GenericError:
                return BusAccessError.GenericError;
            case TlmStatus.AddressError:
                return BusAccessError.AddressError;
            case TlmStatus.CommandError:
                return BusAccessError.CommandError;
            case TlmStatus.BurstError:
                return BusAccessError.BurstError;
            case TlmStatus.ByteEnableError:
                return BusAccessError.ByteEnableError;
            default:
                throw new ArgumentException("Unexpected TLM status");
            }
        }

        private ulong Read(byte dataLength, long offset, byte connectionIndex = 0, bool skipDmi = false)
        {
            var value = ReadInternal(RenodeAction.Read, dataLength, offset, connectionIndex, out var dmiAllowed);
            if(!skipDmi && dmiAllowed)
            {
                TryMapDmiRegion((ulong)offset, true);
            }
            return value;
        }

        private ulong ReadInternal(RenodeAction action, byte dataLength, long offset, byte connectionIndex, out bool dmiAllowed)
        {
            dmiAllowed = false;
            DebugHelper.Assert(dataLength <= 8);
            var extensionFields = GetExtensionFields(out _, out _, out var semihosting, out var initiatorId);
            var dataLengthWithExtensionFields = (byte)(extensionFields | dataLength);
            var onCpuThread = BusController.TryGetCurrentCPU(out var cpu) && cpu.OnPossessedThread;
            if(!DisableDebugAccess && (!onCpuThread || semihosting))
            {
                action = RenodeAction.ReadDebug;
            }
            var request = new RenodeMessage(action, dataLengthWithExtensionFields, connectionIndex, initiatorId, (ulong)offset, 0);

            if(!SendRequest(request, out var response))
            {
                this.Log(LogLevel.Error, "Request to SystemCPeripheral failed, Read will return 0.");
                return 0;
            }

            // Debug transaction doesn't return status in response, so assume ok.
            var status = TlmStatus.Ok;
            if(action != RenodeAction.ReadDebug)
            {
                status = (TlmStatus)response.DataLength;
                if(status != TlmStatus.Ok)
                {
                    this.WarningLog("Read transaction of width {0} to offset 0x{1:X} failed with status: {2}", dataLength, offset, status);
                }
            }

            if(onCpuThread && TryApplyDeferredHalt(initiatorId))
            {
                // The CPU has just been halted to be held in reset, after letting this transaction finish.
                // Faulting, charging transaction time, or mapping DMI would all outlive the reset or deadlock the halting CPU thread.
                return response.Payload;
            }

            if(onCpuThread && !semihosting)
            {
                if(status != TlmStatus.Ok)
                {
                    throw new BusAccessException(TlmStatusErrorToBusAccessError(status));
                }

                TryToSkipTransactionTime(response.Address);
                dmiAllowed = response.ConnectionIndex == DmiSupported;
            }
            return response.Payload;
        }

        private void Write(byte dataLength, long offset, ulong value, byte connectionIndex = 0, bool skipDmi = false)
        {
            WriteInternal(RenodeAction.Write, dataLength, offset, value, connectionIndex, out var dmiAllowed);
            if(!skipDmi && dmiAllowed)
            {
                TryMapDmiRegion((ulong)offset, false);
            }
        }

        private void WriteInternal(RenodeAction action, byte dataLength, long offset, ulong value, byte connectionIndex, out bool dmiAllowed)
        {
            dmiAllowed = false;
            DebugHelper.Assert(dataLength <= 8);
            var extensionFields = GetExtensionFields(out _, out _, out var semihosting, out var initiatorId);
            var dataLengthWithExtensionFields = (byte)(extensionFields | dataLength);
            var onCpuThread = BusController.TryGetCurrentCPU(out var cpu) && cpu.OnPossessedThread;
            if(!DisableDebugAccess && (!onCpuThread || semihosting))
            {
                action = RenodeAction.WriteDebug;
            }
            var request = new RenodeMessage(action, dataLengthWithExtensionFields, connectionIndex, initiatorId, (ulong)offset, value);

            if(!SendRequest(request, out var response))
            {
                this.Log(LogLevel.Error, "Request to SystemCPeripheral failed, Write will have no effect.");
                return;
            }

            // Debug transaction doesn't return status in response, so assume ok.
            var status = TlmStatus.Ok;
            if(action != RenodeAction.WriteDebug)
            {
                status = (TlmStatus)response.DataLength;
                if(status != TlmStatus.Ok)
                {
                    this.WarningLog("Write transaction of width {0} to offset 0x{1:X} failed with status: {2}", dataLength, offset, status);
                }
            }

            if(onCpuThread && TryApplyDeferredHalt(initiatorId))
            {
                // The CPU has just been halted to be held in reset, after letting this transaction finish.
                // Faulting, charging transaction time, or mapping DMI would all outlive the reset or deadlock the halting CPU thread.
                return;
            }

            if(onCpuThread && !semihosting)
            {
                if(status != TlmStatus.Ok)
                {
                    throw new BusAccessException(TlmStatusErrorToBusAccessError(status));
                }

                TryToSkipTransactionTime(response.Address);
                dmiAllowed = response.ConnectionIndex == DmiSupported;
            }
        }

        private ulong GetCurrentVirtualTimeUS()
        {
            // Truncate, as the SystemC integration uses microsecond resolution
            return (ulong)machine.LocalTimeSource.ElapsedVirtualTime.TotalMicroseconds;
        }

        private void SetupTimesync()
        {
            timesyncTimer.Enabled = true;
            var currentQuantum = machine.LocalTimeSource.Quantum;
            AdjustTimesyncToQuantum(currentQuantum, currentQuantum);
            machine.LocalTimeSource.QuantumChanged += AdjustTimesyncToQuantum;
            timesyncTimer.LimitReached += OnTimesyncTimerLimitReached;
        }

        private void TeardownTimesync()
        {
            machine.LocalTimeSource.QuantumChanged -= AdjustTimesyncToQuantum;
            timesyncTimer.LimitReached -= OnTimesyncTimerLimitReached;
            timesyncTimer.Reset();
        }

        private void AdjustTimesyncToQuantum(TimeInterval oldQuantum, TimeInterval newQuantum)
        {
            if(TimeInterval.FromMicroseconds(timesyncTimer.Limit) < newQuantum)
            {
                var newLimit = (ulong)newQuantum.TotalMicroseconds;
                this.Log(LogLevel.Warning, $"Requested time synchronization period of {timesyncTimer.Limit}us is smaller than local time source quantum - synchronization time will be changed to {newLimit}us to match it.");
                timesyncTimer.Limit = newLimit;
            }
        }

        private void OnTimesyncTimerLimitReached()
        {
            machine.LocalTimeSource.ExecuteInNearestSyncedState(_ =>
            {
                var request = new RenodeMessage(RenodeAction.Timesync, 0, 0, 0, 0, GetCurrentVirtualTimeUS());
                SendRequest(request, out var response);
            });
        }

        // NOTE: Don't send anything via the `forwardSocket` from the background connection thread.
        //       This may lead to deadlocks, as SystemC blocks waiting for a response from this thread.
        private void BackwardConnectionLoop()
        {
            while(true)
            {
                if(!ReceiveBackwardRequest(out var message))
                {
                    return;
                }

                lock(initiators)
                {
                    HandleBackwardMessage(message);
                }
            }
        }

        private void HandleBackwardMessage(RenodeMessage message)
        {
            var initiatorId = message.InitiatorId;

            ICPU context = null;
            if(initiators.TryGetValue(initiatorId, out var initiator))
            {
                context = initiator.Cpu;
            }

            switch(message.ActionId)
            {
            case RenodeAction.Init:
                SetupTimesync();
                var timesyncResponse = new RenodeMessage(RenodeAction.Init, 0, 0, 0, 0, (ulong)timeSyncPeriodUS);
                SendBackwardResponse(timesyncResponse);
                break;
            case RenodeAction.GPIOWrite:
                var gpioNumber = (int)message.Address;
                var isSet = message.Payload == 1;
                HandleGpioWrite(gpioNumber, isSet, initiatorId);
                SendBackwardResponse(message);
                this.NoisyLog("SystemC-triggered GPIO {0}, value {1}", gpioNumber, isSet);
                break;
            case RenodeAction.Write:
                bool writeToSharedMem = false;
                if(message.IsSystemBusConnection())
                {
                    var targetMem = BusController.FindMemory(message.Address, context);
                    if(targetMem != null)
                    {
                        writeToSharedMem = targetMem.Peripheral.UsingSharedMemory;
                    }
                    switch(message.DataLength)
                    {
                    case 1:
                        BusController.WriteByte(message.Address, (byte)message.Payload, context);
                        break;
                    case 2:
                        BusController.WriteWord(message.Address, (ushort)message.Payload, context);
                        break;
                    case 4:
                        BusController.WriteDoubleWord(message.Address, (uint)message.Payload, context);
                        break;
                    case 8:
                        BusController.WriteQuadWord(message.Address, message.Payload, context);
                        break;
                    default:
                        this.Log(LogLevel.Error, "SystemC integration error - invalid data length {0} sent through backward connection from the SystemC process.", message.DataLength);
                        break;
                    }
                }
                else
                {
                    directAccessPeripherals[message.GetDirectConnectionIndex()].WriteDirect(
                            message.DataLength, (long)message.Address, message.Payload, message.ConnectionIndex);
                }
                var writeResponseMessage = new RenodeMessage(message.ActionId, message.DataLength,
                        writeToSharedMem ? (byte)RenodeMessage.DMIAllowed : (byte)RenodeMessage.DMINotAllowed, initiatorId, message.Address, message.Payload);
                SendBackwardResponse(writeResponseMessage);
                break;
            case RenodeAction.Read:
                ulong payload = 0;
                bool readFromSharedMem = false;
                if(message.IsSystemBusConnection())
                {
                    var targetMem = BusController.FindMemory(message.Address, context);
                    if(targetMem != null)
                    {
                        readFromSharedMem = targetMem.Peripheral.UsingSharedMemory;
                    }
                    switch(message.DataLength)
                    {
                    case 1:
                        payload = (ulong)BusController.ReadByte(message.Address, context);
                        break;
                    case 2:
                        payload = (ulong)BusController.ReadWord(message.Address, context);
                        break;
                    case 4:
                        payload = (ulong)BusController.ReadDoubleWord(message.Address, context);
                        break;
                    case 8:
                        payload = (ulong)BusController.ReadQuadWord(message.Address, context);
                        break;
                    default:
                        this.Log(LogLevel.Error, "SystemC integration error - invalid data length {0} sent through backward connection from the SystemC process.", message.DataLength);
                        break;
                    }
                }
                else
                {
                    payload = directAccessPeripherals[message.GetDirectConnectionIndex()].ReadDirect(message.DataLength, (long)message.Address, message.ConnectionIndex);
                }
                var readResponseMessage = new RenodeMessage(message.ActionId, message.DataLength,
                        readFromSharedMem ? (byte)RenodeMessage.DMIAllowed : (byte)RenodeMessage.DMINotAllowed, initiatorId, message.Address, payload);

                SendBackwardResponse(readResponseMessage);
                break;
            case RenodeAction.DMIReq:
                var targetMemory = BusController.FindMemory(message.Address, context);
                var mapping = targetMemory?.GetFileMappingParameters(message.Address);
                DMIMessage responseDMIMessage;
                if(mapping == null)
                {
                    responseDMIMessage = new DMIMessage(
                        message.ActionId,
                        RenodeMessage.DMINotAllowed,
                        new FileMappingParameters(0, 0, 0, "", IntPtr.Zero)
                    );
                }
                else
                {
                    responseDMIMessage = new DMIMessage(
                        message.ActionId,
                        RenodeMessage.DMIAllowed,
                        mapping.Value
                    );
                }
                SendBackwardResponseDmi(responseDMIMessage);
                break;
            case RenodeAction.InvalidateTBs:
                TryToInvalidateTBs(message.Address, message.Payload);
                SendBackwardResponse(message);
                break;
            case RenodeAction.InvalidateDmiRange:
                InvalidateDmiRegion(message.Address, message.Payload, initiatorId);
                SendBackwardResponse(message);
                break;
            default:
                OnUnhandledRenodeMessage(message);
                break;
            }
        }

        private void TryToInvalidateTBs(ulong startAddress, ulong endAddress)
        {
            foreach(var translationCPU in machine.GetPeripheralsOfType<CPU.TranslationCPU>())
            {
                translationCPU.OrderTranslationBlocksInvalidation(checked((nint)startAddress), checked((nint)endAddress));
            }
        }

        private void TryToSkipTransactionTime(ulong timeUS)
        {
            if(timeUS == 0)
            {
                return;
            }
            if(BusController.TryGetCurrentCPU(out var icpu))
            {
                var baseCPU = icpu as BaseCPU;
                if(baseCPU != null)
                {
                    baseCPU.SkipTime(TimeInterval.FromMicroseconds(timeUS));
                }
                else
                {
                    this.Log(LogLevel.Error, "Failed to get CPU, all SystemC transactions processed as if they have no duration. This can desynchronize Renode and SystemC simulations.");
                }
            }
        }

        /// <summary>
        /// Corresponds to get_direct_mem_ptr on SystemC side.
        /// After receiving a native pointer, it attempts to register it for use by TranslationCPU.
        /// </summary>
        /// <param name="offset">address in target's address space</param>
        private void TryMapDmiRegion(ulong offset, bool isRead)
        {
            if(disableNativeDmi)
            {
                return;
            }

            if(!useNative || !NativeConfigured)
            {
                return;
            }

            if(!BusController.TryGetCurrentCPU(out var cpu))
            {
                return;
            }

            // RenodeMessage.dataLength field for DMIReq indicates the kind of DMI access being requested.
            var dataLength = isRead ? (byte)TlmCommand.Read : (byte)TlmCommand.Write;
            DebugHelper.Assert(dataLength <= 8);
            var extensionFields = GetExtensionFields(out _, out _, out var semihosting, out var initiatorId);

            DebugHelper.Assert(!semihosting, "Mapping memory during semihosting call is forbidden");

            lock(initiators)
            {
                if(!initiators.TryGetValue(initiatorId, out var initiator))
                {
                    this.WarningLog("Trying to map memory on an undefined initiator with id: {0}", initiatorId);
                    return;
                }
                else if(initiator.IsAddressMapped(offset, isRead ? MappedAccess.Read : MappedAccess.Write))
                {
                    return;
                }
            }

            var dataLengthWithExtensionFields = (byte)(extensionFields | dataLength);
            var request = new RenodeMessage(RenodeAction.DMIReq, dataLengthWithExtensionFields, 0, initiatorId, offset, 0);
            if(!SendDmiRequest(request, out var dmiNativeMessage))
            {
                this.ErrorLog("Unable to receive response to DMI request");
                return;
            }

            var dmiAccess = dmiNativeMessage.DmiAccess;
            var startAddress = dmiNativeMessage.StartAddress;
            var endAddress = dmiNativeMessage.EndAddress;
            var mappedAddress = checked((nint)dmiNativeMessage.Pointer);

            var allowToMap = MapMemoryOnReadOrWriteOnlyDmiGrant ? dmiAccess != DmiAccess.None : dmiAccess == DmiAccess.ReadWrite;
            if(!allowToMap || mappedAddress == IntPtr.Zero || endAddress < startAddress)
            {
                return;
            }

            // Read+Write DMI access was confirmed, proceed to memory mapping.
            var range = startAddress.To(endAddress);
            if(cpu is ICPUWithMMU cpuWithMmu)
            {
                // The DMI region has to be aligned to the guest page size
                // to be registered in tlib. Shrink the range to the aligned
                // part of the region so that no memory outside of it is mapped.
                var pageSize = cpuWithMmu.PageSize;
                var alignedStartAddress = range.StartAddress.AlignUpToMultipleOf(pageSize);
                var alignedEndAddressExclusive = (range.EndAddress + 1).AlignDownToMultipleOf(pageSize);
                if(alignedEndAddressExclusive <= alignedStartAddress)
                {
                    this.WarningLog("SystemC returned a DMI region {0} that doesn't cover a full guest page, memory won't be mapped", range);
                    return;
                }
                range = new Range(alignedStartAddress, alignedEndAddressExclusive - alignedStartAddress);
            }

            if(!range.Contains(offset))
            {
                this.WarningLog("SystemC returned a DMI region {0} that does not contain requested offset 0x{1:X}.", range, offset);
                return;
            }

            lock(initiators)
            {
                if(!initiators.TryGetValue(initiatorId, out var initiator))
                {
                    return;
                }

                var rangesToMap = initiator.RegisterMappedRanges(range, dmiAccess.ToMappedAccess());
                if(rangesToMap.Count == 0)
                {
                    return;
                }

                this.DebugLog("Requested mapped SystemC DMI region {0}", range);
                machine.LocalTimeSource.ExecuteInNearestSyncedState(_ =>
                {
                    MapRanges(rangesToMap, startAddress, mappedAddress, cpu);
                    this.DebugLog("Mapped SystemC DMI region {0}", range);
                }, true);
            }
        }

        private void MapRanges(List<(Range, MappedAccess)> rangesToMap, ulong startAddress, nint mappedAddress, ICPU cpu)
        {
            foreach(var (rangeToMap, access) in rangesToMap)
            {
                var pointerOffset = (long)(rangeToMap.StartAddress - startAddress);
                var rangeMappedAddress = new IntPtr(mappedAddress + pointerOffset);
                BusController.MapMemory(new DmiMappedSegment(rangeToMap.StartAddress, rangeToMap.Size, rangeMappedAddress, access), this, context: cpu as ICPUWithMappedMemory);
            }
        }

        private void InvalidateDmiRegion(ulong startAddress, ulong endAddress, uint initiatorId)
        {
            if(startAddress == 0 && endAddress == ulong.MaxValue)
            {
                // <0, ulong.MaxValue> ranges aren't currently supported
                endAddress -= 1;
            }

            lock(initiators)
            {
                if(!initiators.TryGetValue(initiatorId, out var initiator))
                {
                    return;
                }

                if(initiator.Cpu is not TranslationCPU translationCpu)
                {
                    this.WarningLog("Ensure there is at least one uniquely identifiable CPU initiator registered for the peripheral");
                    return;
                }

                var range = (startAddress).To(endAddress);
                // The range has to be aligned to the guest page size
                // to be unregistered from tlib. Expand it to the
                // aligned boundaries to make sure the whole region
                // is invalidated.
                var pageSize = translationCpu.PageSize;
                var alignedStartAddress = range.StartAddress.AlignDownToMultipleOf(pageSize);
                var alignedEndAddressExclusive = (range.EndAddress + 1).AlignUpToMultipleOf(pageSize);
                range = new Range(alignedStartAddress, alignedEndAddressExclusive - alignedStartAddress);

                var intersectingRanges = initiator.UnregisterMappedRanges(range);
                if(intersectingRanges.Count == 0)
                {
                    return;
                }

                this.DebugLog("Requested invalidation of SystemC DMI region <0x{0:X}, 0x{1:X}>", startAddress, endAddress);
                machine.LocalTimeSource.ExecuteInNearestSyncedState(_ =>
                {
                    UnmapRanges(intersectingRanges, initiator);
                    this.DebugLog("Invalidated SystemC DMI region <0x{0:X}, 0x{1:X}>", startAddress, endAddress);
                }, true);
            }
        }

        private void UnmapRanges(IEnumerable<Range> ranges, Initiator initiator)
        {
            var translationCpu = initiator.Cpu as TranslationCPU;
            var baseAddresses = BusController.GetRegisteredPeripherals(translationCpu)
                .Where(registered => registered.Peripheral == this)
                .Select(registered => registered.RegistrationPoint.Range.StartAddress - registered.RegistrationPoint.Offset)
                .ToList();
            if(!baseAddresses.Any())
            {
                this.ErrorLog("Unable to unmap DMI regions of {0}: the peripheral is not registered for this CPU", GetCpuDescription(translationCpu));
                return;
            }

            foreach(var range in ranges)
            {
                foreach(var baseAddress in baseAddresses)
                {
                    // MapMemory supports mapping segments with addresses relative to owner peripheral.
                    // UnmapMemory always assumes absolute address, so take a registration offset into account.
                    var invalidatedRange = new Range(checked(baseAddress + range.StartAddress), range.Size);
                    try
                    {
                        BusController.UnmapMemory(invalidatedRange, context: translationCpu);
                    }
                    catch(RecoverableException)
                    {
                        this.DebugLog("Invalidated memory region is already unmapped {0}", invalidatedRange);
                    }
                    translationCpu.OrderTranslationBlocksInvalidation(checked((nint)invalidatedRange.StartAddress), checked((nint)invalidatedRange.EndAddress));
                    this.DebugLog("Unmapped SystemC DMI region {0}", invalidatedRange);
                }
            }
        }

        private void InvalidateAllDmiRegions()
        {
            lock(initiators)
            {
                foreach(var initiatorId in initiators.Keys)
                {
                    InvalidateDmiRegion(0, ulong.MaxValue, initiatorId);
                }
            }
        }

        private bool TryApplyDeferredHalt(uint initiatorId)
        {
            lock(initiators)
            {
                if(initiators.TryGetValue(initiatorId, out var initiator) && initiator.DeferredHalt)
                {
                    initiator.Cpu.IsHalted = true;
                    initiator.DeferredHalt = false;
                    this.DebugLog("CPU halted after reset signal assertion, once the pending transaction finished");
                    return true;
                }
                return false;
            }
        }

        private byte GetExtensionFields(out bool secure, out bool privileged, out bool semihosting, out uint initiatorId)
        {
            initiatorId = 0;
            if(BusController.TryGetTransactionInitiator(out var initiator))
            {
                if(initiator is CPUCore cpu)
                {
                    initiatorId = cpu.MultiprocessingId;
                }
            }
            if(BusController.TryGetCurrentContextState<CortexM.ContextState>(out var _, out var cpuState))
            {
                secure = cpuState.CpuSecure;
                privileged = cpuState.Privileged;
                semihosting = cpuState.Semihosting;
            }
            else
            {
                // Default values when transaction state isn't available.
                secure = true;
                privileged = true;
                semihosting = false;
            }

            return GetExtensionFieldsMask(secure, privileged);
        }

        private byte GetExtensionFieldsMask(bool secure, bool privileged)
        {
            byte mask = 0;
            if(secure)
            {
                mask |= 1 << 4;
            }
            if(privileged)
            {
                mask |= 1 << 5;
            }
            return mask;
        }

        private bool disableNativeDmi;
        private readonly LimitTimer timesyncTimer;
        private readonly Dictionary<int, IDirectAccessPeripheral> directAccessPeripherals;
        private readonly Dictionary<uint, Initiator> initiators = new Dictionary<uint, Initiator>();
        private readonly int timeSyncPeriodUS;
        private const int DmiSupported = 1;

        private sealed class Initiator
        {
            public Initiator(ICPU cpu)
            {
                Cpu = cpu;
                readMappings = new MinimalRangesCollection();
                writeMappings = new MinimalRangesCollection();
            }

            public bool IsAddressMapped(ulong address, MappedAccess access)
            {
                return access switch
                {
                    MappedAccess.Read => readMappings.ContainsPoint(address),
                    MappedAccess.Write => writeMappings.ContainsPoint(address),
                    _ => throw new ArgumentException($"Unhandled {nameof(MappedAccess)} variant: {access}"),
                };
            }

            public List<(Range, MappedAccess)> RegisterMappedRanges(Range range, MappedAccess access)
            {
                // NOTE: Since the actual mapping/unmapping operation happen in the nearest sync state
                // this function needs to return a non-lazy evaluated result (i.e. not a LINQ expression)
                // to ensure that the result doesn't change by the time the actual mapping/unmapping happens.

                IEnumerable<Range> newReads = [];
                IEnumerable<Range> newWrites = [];
                var newAlls = new MinimalRangesCollection();

                if(access.HasFlag(MappedAccess.Read))
                {
                    newAlls.AddAll(writeMappings.Select(r => r.Intersect(range)).OfType<Range>());
                    newReads = SubtractAll(range, readMappings);
                    readMappings.Add(range);
                }
                if(access.HasFlag(MappedAccess.Write))
                {
                    newAlls.AddAll(readMappings.Select(r => r.Intersect(range)).OfType<Range>());
                    newWrites = SubtractAll(range, writeMappings);
                    writeMappings.Add(range);
                }

                foreach(var all in newAlls)
                {
                    newReads = newReads.SelectMany(r => r.Subtract(all));
                    newWrites = newWrites.SelectMany(r => r.Subtract(all));
                }

                return [
                    ..newReads.Select(r => (r, MappedAccess.Read)),
                    ..newWrites.Select(r => (r, MappedAccess.Write)),
                    ..newAlls.Select(r => (r, MappedAccess.All)),
                ];
            }

            public List<Range> UnregisterMappedRanges(Range range)
            {
                // NOTE: Since the actual mapping/unmapping operation happen in the nearest sync state
                // this function needs to return a non-lazy evaluated result (i.e. not a LINQ expression)
                // to ensure that the result doesn't change by the time the actual mapping/unmapping happens.

                // Unmapping happens regardless of the mapped access modes
                var toUnmap = new MinimalRangesCollection([..readMappings, ..writeMappings]).Select(r => r.Intersect(range)).OfType<Range>().ToList();
                foreach(var r in toUnmap)
                {
                    readMappings.Remove(r);
                    writeMappings.Remove(r);
                }
                return toUnmap;
            }

            public ICPU Cpu { get; }

            public bool DeferredHalt { get; set; }

            private static IEnumerable<Range> SubtractAll(Range range, IEnumerable<Range> toRemove)
            {
                var collection = new MinimalRangesCollection([range]);
                foreach(var r in toRemove)
                {
                    collection.Remove(r);
                }
                return collection;
            }

            private readonly MinimalRangesCollection readMappings;
            private readonly MinimalRangesCollection writeMappings;
        }

        private sealed class DmiMappedSegment : IMappedSegment
        {
            public DmiMappedSegment(ulong startingOffset, ulong size, IntPtr pointer, MappedAccess mappedAccess)
            {
                StartingOffset = startingOffset;
                Size = size;
                Pointer = pointer;
                MappedAccess = mappedAccess;
            }

            public void Touch()
            {
                // intentionally left blank
            }

            public IntPtr Pointer { get; }

            public ulong StartingOffset { get; }

            public ulong Size { get; }

            public MappedAccess MappedAccess { get; }
        }
    }
}
