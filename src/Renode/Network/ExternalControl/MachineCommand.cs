//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
using System;

#nullable enable

namespace Antmicro.Renode.Network.ExternalControl;

public class MachineCommand(ExternalControlEndpoint parent) : BaseCommand(parent)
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
            machine.RequestReset();
            return MessagePayload.Success(Identifier);

        default:
            return MessagePayload.Error(Identifier, "Unexpected command format");
        }
    }

    public override Command Identifier => Command.Machine;

    private enum Operation : byte
    {
        Reset = 0,
    }
}
