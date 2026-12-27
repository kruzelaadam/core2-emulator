using System;
using System.Collections.Generic;
using System.IO;
using Antmicro.Renode.Core;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Logging.Profiling;
using Antmicro.Renode.Peripherals.CPU;

namespace Antmicro.Renode.Strict
{
    // What a real Cortex-M0+ turns into a HardFault and Renode lets through
    public static class StrictMemory
    {
        public static void StrictMem(this TranslationCPU cpu, string file)
        {
            var seen = new HashSet<ulong>();
            long n = 0;
            File.WriteAllText(file, "");
            cpu.SetHookAtMemoryAccess((pc, op, va, pa, width, value) =>
            {
                if(op == MemoryOperation.InsnFetch) return;
                n++;
                var w = (uint)width; if(w > 4) w /= 8;      // bits or bytes
                string bad = null;
                if(w > 1 && (va & (w - 1)) != 0) bad = "UNALIGNED";
                else if(!((va < 0x80000) || (va >= 0x20000000 && va < 0x20020000) || (va >= 0x20200000 && va < 0x20200400)
                       || (va >= 0x40000000 && va < 0x40003000) || (va >= 0xE0000000 && va < 0xE0100000))) bad = "NOMEM";
                else if(op == MemoryOperation.MemoryWrite && va < 0x80000) bad = "FLASHWRITE";
                if(n == 1000) File.AppendAllText(file, "alive\n");
                if(bad != null && seen.Add(pc * 4 + (ulong)bad[0] % 4))
                    File.AppendAllText(file, string.Format("{0} pc=0x{1:X} addr=0x{2:X} width={3} op={4} lr=0x{5:X}\n", bad, pc, va, width, op, cpu.GetRegister(14).RawValue));
            });
        }
    }
}
