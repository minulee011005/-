"""학습 중 GPU 사용량을 읽어요 (Apple Silicon / NVIDIA)."""

from __future__ import annotations

import re
import subprocess

import torch


def gpu_stats() -> dict[str, float]:
    """지금의 GPU 사용량. 읽을 수 없는 항목은 빼고 돌려줘요."""
    stats: dict[str, float] = {}
    if torch.cuda.is_available():
        stats["gpu/memory_allocated_mb"] = torch.cuda.memory_allocated() / 2**20
        try:
            stats["gpu/utilization_percent"] = float(torch.cuda.utilization())
        except Exception:
            pass
        return stats
    if torch.backends.mps.is_available():
        # 이 학습이 GPU에 올려 둔 메모리
        stats["gpu/memory_allocated_mb"] = torch.mps.current_allocated_memory() / 2**20
        stats["gpu/memory_reserved_mb"] = torch.mps.driver_allocated_memory() / 2**20
        # 맥 전체의 GPU 사용률 (관리자 권한 없이 읽을 수 있는 값)
        try:
            out = subprocess.run(
                ["ioreg", "-r", "-d", "1", "-w", "0", "-c", "IOAccelerator"],
                capture_output=True,
                text=True,
                timeout=2,
            ).stdout
            found = re.search(r'"Device Utilization %"=(\d+)', out)
            if found:
                stats["gpu/utilization_percent"] = float(found.group(1))
        except Exception:
            pass
    return stats
