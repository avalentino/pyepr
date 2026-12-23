"""PyTest configuration."""

import numpy as np

import epr


def pytest_report_header(config, start_path):  # noqa: ARG001
    return [
        f"numpy.__vaerion__: {np.__version__}",
        f"epr.__version__: {epr.__version__}",
        f"epr.EPR_C_API_VERSION: {epr.EPR_C_API_VERSION}",
    ]
