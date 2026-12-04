//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//

using Antmicro.Renode.Core;
using Antmicro.Renode.Peripherals.Bus;

namespace Antmicro.Renode.Peripherals.CPU
{
    public class SampleStateAwareReader : BasicBusPeripheral
    {
        public SampleStateAwareReader(IMachine machine) : base(machine)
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
    }
}
