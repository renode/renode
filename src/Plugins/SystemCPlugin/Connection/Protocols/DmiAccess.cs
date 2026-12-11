//
// Copyright (c) 2010-2026 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
using System;

using Antmicro.Renode.Core;

namespace Antmicro.Renode.Peripherals.SystemC
{
    /// <summary>
    /// It corresponds to tlm::tlm_dmi::dmi_access_e.
    /// </summary>
    [Flags]
    public enum DmiAccess : byte
    {
        None = 0,
        Read = 1 << 0,
        Write = 1 << 1,
        ReadWrite = Read | Write,
    }

    public static class DmiAccessExtensions
    {
        public static MappedAccess ToMappedAccess(this DmiAccess dmi)
        {
            return dmi switch
            {
                DmiAccess.Read => MappedAccess.Read,
                DmiAccess.Write => MappedAccess.Write,
                DmiAccess.ReadWrite => MappedAccess.All,
                _ => throw new ArgumentException($"Unhandled {nameof(DmiAccess)} value: {dmi}"),
            };
        }
    }
}
