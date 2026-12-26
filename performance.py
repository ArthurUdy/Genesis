"""Sample Windows CPU and render-adapter load for one live Godot window."""
import ctypes as ct
from pathlib import Path
import sys
import time

from common import atomic


kernel = ct.WinDLL("kernel32")
kernel.OpenProcess.restype = ct.c_void_p
kernel.WaitForSingleObject.argtypes = [ct.c_void_p, ct.c_ulong]
kernel.CloseHandle.argtypes = [ct.c_void_p]


def cpu_times():
    idle, system, user = ct.c_uint64(), ct.c_uint64(), ct.c_uint64()
    if kernel.GetSystemTimes(ct.byref(idle), ct.byref(system), ct.byref(user)):
        # Windows includes idle time in the kernel counter.
        return idle.value, system.value + user.value


def cpu_load(previous, current):
    if previous and current:
        total = current[1] - previous[1]
        idle = current[0] - previous[0]
        if 0 <= idle <= total and total > 0:
            return round(100 * (total - idle) / total)


def find_adapter(nvml, name):
    count = ct.c_uint()
    if nvml.nvmlDeviceGetCount_v2(ct.byref(count)) != 0:
        return
    for index in range(count.value):
        handle = ct.c_void_p()
        if nvml.nvmlDeviceGetHandleByIndex_v2(index, ct.byref(handle)) != 0:
            continue
        model = ct.create_string_buffer(128)
        if nvml.nvmlDeviceGetName(handle, model, len(model)) == 0 and model.value == name.encode():
            return handle


def gpu_load(nvml, adapter):
    if adapter:
        rates = (ct.c_uint * 2)()  # NVML utilization: GPU, memory
        if nvml.nvmlDeviceGetUtilizationRates(adapter, rates) == 0 and rates[0] <= 100:
            return rates[0]


def monitor(session, pid, device):
    synchronize = 0x00100000
    process = kernel.OpenProcess(synchronize, False, pid)
    if not process:
        return
    nvml = adapter = None
    try:
        if device.startswith("NVIDIA"):
            try:
                driver = ct.WinDLL("nvml.dll")
                if driver.nvmlInit_v2() == 0:
                    nvml = driver
                    adapter = find_adapter(nvml, device)
            except (OSError, AttributeError):
                pass
        previous = cpu_times()
        wait_timeout = 258
        while kernel.WaitForSingleObject(process, 1000) == wait_timeout:
            current = cpu_times()
            sample = dict(pid=pid, timestamp=time.time(), cpu=cpu_load(previous, current),
                          gpu=gpu_load(nvml, adapter))
            previous = current
            try:
                atomic(session / "performance.json", sample)
            except OSError:
                continue
    finally:
        if nvml:
            nvml.nvmlShutdown()
        kernel.CloseHandle(process)


if __name__ == "__main__":
    monitor(Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3])
