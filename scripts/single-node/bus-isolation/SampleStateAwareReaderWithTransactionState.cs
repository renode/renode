//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
using System.Collections.Generic;

using Antmicro.Renode.Core;
using Antmicro.Renode.Peripherals.Bus;

namespace Antmicro.Renode.Peripherals.CPU
{
    public class SampleStateAwareReaderWithTransactionState : BasicBusPeripheral, IPeripheralWithTransactionState
    {
        public SampleStateAwareReaderWithTransactionState(IMachine machine) : base(machine)
        {
            // Intentionally left blank.
        }

        public override void Reset()
        {
            // Intentionally left blank.
        }

        public uint Read(ulong address, ulong state)
        {
            return BusController.ReadDoubleWord(address, context: this, cpuState: state);
        }

        public uint ReadUsingStateObj(ulong address)
        {
            if(!TryConvertUlongToStateObj(0, out var contextState))
            {
                return 0;
            }
            return BusController.ReadDoubleWordWithState(address, this, contextState);
        }

        public bool TryConvertStateObjToUlong(IContextState stateObj, out ulong? state)
        {
            state = null;
            if((stateObj == null) || !(stateObj is CortexM.ContextState cpuStateObj))
            {
                return false;
            }
            state = 0UL;
            state |= cpuStateObj.Privileged ? 1UL : 0;
            state |= cpuStateObj.CpuSecure ? 2UL : 0;
            state |= cpuStateObj.AttributionSecure ? 4UL : 0;
            return true;
        }

        public bool TryConvertUlongToStateObj(ulong? state, out IContextState stateObj)
        {
            stateObj = null;
            if(!state.HasValue)
            {
                return false;
            }
            var cpuStateObj = new CortexM.ContextState
            {
                Privileged = (state & 1UL) == 1UL,
                CpuSecure = (state & 2UL) == 2UL,
                AttributionSecure = (state & 4UL) == 4UL,
            };
            stateObj = cpuStateObj;
            return true;
        }

        public IReadOnlyDictionary<string, int> StateBits { get { return stateBits; } }

        private static readonly IReadOnlyDictionary<string, int> stateBits = new Dictionary<string, int>
        {
            ["privileged"] = 0,
            ["cpuSecure"] = 1,
            ["attributionSecure"] = 2,
        };
    }
}
