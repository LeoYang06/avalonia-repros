using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

namespace BackdropEffectMemory.Repro.Diagnostics;

public readonly record struct ProcessMetricsSnapshot(
    double GcManagedMb,
    double WorkingSetMb,
    double PrivateCommitMb,
    double? GpuSharedMb,
    double? GpuDedicatedMb,
    double? Gpu3DPercent,
    double CpuPercent);

/// <summary>
/// Collects authoritative OS-level process memory and Windows GPU PDH counters:
/// - GC.GetTotalMemory(false) (Managed Heap)
/// - Win32 GetProcessMemoryInfo (PrivateUsage commit charge &amp; WorkingSetSize)
/// - PDH \GPU Process Memory(pid_*)\Shared Usage &amp; Dedicated Usage
/// - PDH \GPU Engine(pid_*engtype_3D)\Utilization Percentage
/// - Process CPU %
/// </summary>
public sealed class WindowsProcessMetrics : IDisposable
{
    private const uint PdhFmtDouble = 0x00000200;
    private const uint PdhMoreData = 0x800007D2;
    private const double BytesPerMb = 1024.0 * 1024.0;

    private readonly Process _process;
    private readonly int _processId;
    private IntPtr _query;
    private IntPtr _gpu3DCounter;
    private IntPtr _gpuSharedMemCounter;
    private IntPtr _gpuDedicatedMemCounter;
    private bool _pdhPrimed;
    private bool _disposed;

    private TimeSpan _lastCpuTime;
    private long _lastWallTimestamp;

    public WindowsProcessMetrics()
    {
        _process = Process.GetCurrentProcess();
        _processId = _process.Id;
        _lastCpuTime = _process.TotalProcessorTime;
        _lastWallTimestamp = Stopwatch.GetTimestamp();
        TryOpenPdhQuery();
    }

    public ProcessMetricsSnapshot Capture()
    {
        _process.Refresh();

        var nowTimestamp = Stopwatch.GetTimestamp();
        var elapsedSeconds = Stopwatch.GetElapsedTime(_lastWallTimestamp, nowTimestamp).TotalSeconds;
        var currentCpuTime = _process.TotalProcessorTime;
        var cpuDeltaMs = (currentCpuTime - _lastCpuTime).TotalMilliseconds;

        _lastWallTimestamp = nowTimestamp;
        _lastCpuTime = currentCpuTime;

        var cpuPercent = elapsedSeconds > 0
            ? Math.Clamp(cpuDeltaMs / (elapsedSeconds * 1000.0 * Environment.ProcessorCount) * 100.0, 0.0, 100.0)
            : 0.0;

        var gcManagedMb = GC.GetTotalMemory(false) / BytesPerMb;

        double workingSetMb;
        double privateCommitMb;
        if (OperatingSystem.IsWindows() && TryGetWin32MemoryInfo(_process.Handle, out var wsBytes, out var privateBytes))
        {
            workingSetMb = wsBytes / BytesPerMb;
            privateCommitMb = privateBytes / BytesPerMb;
        }
        else
        {
            workingSetMb = _process.WorkingSet64 / BytesPerMb;
            privateCommitMb = _process.PrivateMemorySize64 / BytesPerMb;
        }

        double? gpu3DPercent = null;
        double? gpuSharedMb = null;
        double? gpuDedicatedMb = null;

        if (!_disposed && OperatingSystem.IsWindows())
        {
            if (_query == IntPtr.Zero)
            {
                TryOpenPdhQuery();
            }

            if (_query != IntPtr.Zero && PdhCollectQueryData(_query) == 0)
            {
                if (_pdhPrimed)
                {
                    var rawGpu3D = ReadSummedCounterArray(_gpu3DCounter);
                    if (rawGpu3D.HasValue)
                    {
                        gpu3DPercent = Math.Clamp(rawGpu3D.Value, 0.0, 100.0);
                    }
                }
                else
                {
                    _pdhPrimed = true;
                }

                var rawSharedBytes = ReadSummedCounterArray(_gpuSharedMemCounter);
                if (rawSharedBytes.HasValue)
                {
                    gpuSharedMb = rawSharedBytes.Value / BytesPerMb;
                }

                var rawDedicatedBytes = ReadSummedCounterArray(_gpuDedicatedMemCounter);
                if (rawDedicatedBytes.HasValue)
                {
                    gpuDedicatedMb = rawDedicatedBytes.Value / BytesPerMb;
                }
            }
        }

        return new ProcessMetricsSnapshot(
            gcManagedMb,
            workingSetMb,
            privateCommitMb,
            gpuSharedMb,
            gpuDedicatedMb,
            gpu3DPercent,
            cpuPercent);
    }

    private bool TryOpenPdhQuery()
    {
        if (!OperatingSystem.IsWindows())
        {
            return false;
        }

        if (PdhOpenQuery(null, IntPtr.Zero, out _query) != 0)
        {
            _query = IntPtr.Zero;
            return false;
        }

        _ = PdhAddEnglishCounterW(_query, $@"\GPU Engine(pid_{_processId}_*engtype_3D)\Utilization Percentage", IntPtr.Zero, out _gpu3DCounter);
        _ = PdhAddEnglishCounterW(_query, $@"\GPU Process Memory(pid_{_processId}_*)\Shared Usage", IntPtr.Zero, out _gpuSharedMemCounter);
        _ = PdhAddEnglishCounterW(_query, $@"\GPU Process Memory(pid_{_processId}_*)\Dedicated Usage", IntPtr.Zero, out _gpuDedicatedMemCounter);

        if (_gpu3DCounter == IntPtr.Zero && _gpuSharedMemCounter == IntPtr.Zero && _gpuDedicatedMemCounter == IntPtr.Zero)
        {
            ClosePdhQuery();
            return false;
        }

        // Prime initial PDH sample so the first Capture() after warmup already has valid rate counters.
        _ = PdhCollectQueryData(_query);
        _pdhPrimed = true;
        return true;
    }

    private static bool TryGetWin32MemoryInfo(IntPtr processHandle, out ulong workingSetBytes, out ulong privateUsageBytes)
    {
        var counters = new ProcessMemoryCountersEx
        {
            cb = (uint)Marshal.SizeOf<ProcessMemoryCountersEx>()
        };

        if (K32GetProcessMemoryInfo(processHandle, out counters, counters.cb))
        {
            workingSetBytes = counters.WorkingSetSize.ToUInt64();
            privateUsageBytes = counters.PrivateUsage.ToUInt64();
            return true;
        }

        workingSetBytes = 0;
        privateUsageBytes = 0;
        return false;
    }

    private static double? ReadSummedCounterArray(IntPtr counter)
    {
        if (counter == IntPtr.Zero)
        {
            return null;
        }

        uint bufferSize = 0;
        uint itemCount = 0;
        var status = PdhGetFormattedCounterArrayW(counter, PdhFmtDouble, ref bufferSize, ref itemCount, IntPtr.Zero);
        if (status != PdhMoreData || bufferSize == 0 || itemCount == 0)
        {
            return null;
        }

        var buffer = Marshal.AllocHGlobal((int)bufferSize);
        try
        {
            status = PdhGetFormattedCounterArrayW(counter, PdhFmtDouble, ref bufferSize, ref itemCount, buffer);
            if (status != 0)
            {
                return null;
            }

            var itemSize = Marshal.SizeOf<PdhFmtCounterValueItem>();
            double sum = 0.0;
            var validCount = 0;

            for (var i = 0; i < itemCount; i++)
            {
                var itemPtr = IntPtr.Add(buffer, i * itemSize);
                var item = Marshal.PtrToStructure<PdhFmtCounterValueItem>(itemPtr);
                if (item.FmtValue.CStatus == 0 && !double.IsNaN(item.FmtValue.DoubleValue) && !double.IsInfinity(item.FmtValue.DoubleValue))
                {
                    sum += item.FmtValue.DoubleValue;
                    validCount++;
                }
            }

            return validCount > 0 ? sum : null;
        }
        finally
        {
            Marshal.FreeHGlobal(buffer);
        }
    }

    private void ClosePdhQuery()
    {
        if (_query != IntPtr.Zero)
        {
            _ = PdhCloseQuery(_query);
            _query = IntPtr.Zero;
            _gpu3DCounter = IntPtr.Zero;
            _gpuSharedMemCounter = IntPtr.Zero;
            _gpuDedicatedMemCounter = IntPtr.Zero;
            _pdhPrimed = false;
        }
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        ClosePdhQuery();
        _process.Dispose();
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ProcessMemoryCountersEx
    {
        public uint cb;
        public uint PageFaultCount;
        public UIntPtr PeakWorkingSetSize;
        public UIntPtr WorkingSetSize;
        public UIntPtr QuotaPeakPagedPoolUsage;
        public UIntPtr QuotaPagedPoolUsage;
        public UIntPtr QuotaPeakNonPagedPoolUsage;
        public UIntPtr QuotaNonPagedPoolUsage;
        public UIntPtr PagefileUsage;
        public UIntPtr PeakPagefileUsage;
        public UIntPtr PrivateUsage;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PdhFmtCounterValue
    {
        public uint CStatus;
        public double DoubleValue;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PdhFmtCounterValueItem
    {
        public IntPtr SzName;
        public PdhFmtCounterValue FmtValue;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool K32GetProcessMemoryInfo(IntPtr hProcess, out ProcessMemoryCountersEx ppsmemCounters, uint cb);

    [DllImport("pdh.dll", CharSet = CharSet.Unicode)]
    private static extern uint PdhOpenQuery(string? szDataSource, IntPtr dwUserData, out IntPtr phQuery);

    [DllImport("pdh.dll", CharSet = CharSet.Unicode)]
    private static extern uint PdhAddEnglishCounterW(IntPtr hQuery, string szFullCounterPath, IntPtr dwUserData, out IntPtr phCounter);

    [DllImport("pdh.dll")]
    private static extern uint PdhCollectQueryData(IntPtr hQuery);

    [DllImport("pdh.dll", CharSet = CharSet.Unicode)]
    private static extern uint PdhGetFormattedCounterArrayW(
        IntPtr hCounter,
        uint dwFormat,
        ref uint lpdwBufferSize,
        ref uint lpdwItemCount,
        IntPtr itemBuffer);

    [DllImport("pdh.dll")]
    private static extern uint PdhCloseQuery(IntPtr hQuery);
}
