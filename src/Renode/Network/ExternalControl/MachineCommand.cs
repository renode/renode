//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
using System;
using System.Collections.Generic;
using System.Threading;

using Antmicro.Renode.Core;

#nullable enable

namespace Antmicro.Renode.Network.ExternalControl;

public class MachineCommand(ExternalControlEndpoint parent) : BaseCommand(parent), IDisposable
{
    public override MessagePayload Invoke(MessagePayload payload)
    {
        var data = payload.Data;
        if(data.Length < sizeof(int) || !Machines.TryGetMachine(BitConverter.ToInt32(data), out var machine))
        {
            return MessagePayload.Error(Identifier, "Invalid machine id");
        }

        switch(data[sizeof(int)..])
        {
        case [(byte)Operation.Reset]:
            // Resets the machine at the next synchronization point, because the request can come from
            // a bus access callback, and a reset during the access hangs or doesn't restart the CPU.
            // A paused machine also resets only there, when the emulation runs again. An immediate reset would
            // send the reset event while the client still waits for this request, which `serialize_requests` forbids.
            machine.RequestReset();
            return MessagePayload.Success(Identifier);

        case [(byte)Operation.RegisterResetEvent, .. var eventDescriptor] when eventDescriptor.Length == sizeof(int):
            RegisterResetEvent(machine, BitConverter.ToInt32(eventDescriptor));
            return MessagePayload.Success(Identifier);

        default:
            return MessagePayload.Error(Identifier, "Unexpected command format");
        }
    }

    public void Dispose()
    {
        using var scope = resetHandlersLock.EnterScope();
        foreach(var (machine, handler) in resetHandlers)
        {
            machine.MachineReset -= handler;
        }
        resetHandlers.Clear();
    }

    public override Command Identifier => Command.Machine;

    private void RegisterResetEvent(IMachine machine, int eventDescriptor)
    {
        Action<IMachine> handler = _ => SendResetEvent(eventDescriptor);
        using var scope = resetHandlersLock.EnterScope();
        resetHandlers.Add((machine, handler));
        machine.MachineReset += handler;
    }

    private void SendResetEvent(int eventDescriptor)
    {
        var timestamp = EmulationManager.Instance.CurrentEmulation.MasterTimeSource.ElapsedVirtualTime.TotalNanoseconds;
        var response = parent.SendRequest(MessagePayload.Event(Identifier, eventDescriptor, timestamp));
        response.LogOnError(Identifier, parent.Owner);
    }

    private readonly List<(IMachine Machine, Action<IMachine> Handler)> resetHandlers = new();
    private readonly Lock resetHandlersLock = new();

    private enum Operation : byte
    {
        Reset = 0,
        RegisterResetEvent,
    }
}
