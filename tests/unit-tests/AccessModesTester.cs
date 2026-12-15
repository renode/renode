//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
using System;
using System.Linq;
using System.Runtime.InteropServices;

using Antmicro.Renode.Core;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Peripherals.Bus;

namespace Antmicro.Renode.Peripherals.Mocks;

public class AccessModesTester(IMachine machine): BasicBusPeripheral(machine), IDoubleWordPeripheral, IKnownSize
{
    public override void Reset()
    {
        if(mappedSegment is not null)
        {
            var registrationPoint = BusController.GetRegistrationPoints(this).First();

            this.InfoLog("Unmapping memory");
            BusController.UnmapMemory(mappedSegment.GetRange().ShiftBy((long)registrationPoint.StartingPoint));
            mappedSegment.Dispose();
        }
    }

    public uint ReadDoubleWord(long offset)
    {
        if(mappedSegment is null)
        {
            this.InfoLog("Mapping memory for writing");
            mappedSegment = new Segment(0x0, (ulong)Size, MappedAccess.Write);
            BusController.MapMemory(mappedSegment, this);
            return 0x11223344;
        }
        else if(mappedSegment.MappedAccess == MappedAccess.Write)
        {
            this.InfoLog("Mapping memory for all accesses");
            mappedSegment.MappedAccess = MappedAccess.All;
            BusController.MapMemory(mappedSegment, this);
            return 0x44332211;
        }
        this.ErrorLog("Unmapped read!");
        throw new BusAccessException(BusAccessError.GenericError);
    }

    public void WriteDoubleWord(long offset, uint value)
    {
        this.ErrorLog("Unmapped write!");
    }

    public long Size => 0x400;

    private Segment mappedSegment;

    private unsafe class Segment : IMappedSegment, IDisposable
    {
        public Segment(ulong offset, ulong size, MappedAccess access)
        {
            Pointer = (nint)NativeMemory.AllocZeroed((nuint)size);
            StartingOffset = offset;
            Size = size;
            MappedAccess = access;
        }

        public void Touch()
        {
            // Nothing to do
        }

        public void Dispose()
        {
            NativeMemory.Free((void *)Pointer);
        }

        public nint Pointer { get; }

        public ulong StartingOffset { get; }

        public ulong Size { get; }

        public MappedAccess MappedAccess { get; set; }
    }
}
