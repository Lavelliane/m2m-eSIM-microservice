FROM python:3.11-slim

# Create a consistent working directory.  Everything will live under
# /usr/src/app and the ``m2m_rsp_sim`` package will be copied
# underneath it, preserving its importable structure.
WORKDIR /usr/src/app

# Copy dependencies first to leverage build caching.  The
# requirements.txt file is located at the root of the build context.
COPY requirements.txt ./requirements.txt
RUN pip install --no-cache-dir -r requirements.txt

# Copy the entire repository contents into a subdirectory named
# ``m2m_rsp_sim`` inside the workdir.  This ensures that the package
# structure is preserved (i.e. ``/usr/src/app/m2m_rsp_sim/app/...``)
# and ``python -m m2m_rsp_sim.*`` works correctly.
COPY . ./m2m_rsp_sim

# Default command: run the SM‑DP service.  ``CMD`` can be overridden
# per service in docker-compose.yml.
CMD ["python", "-m", "uvicorn", "m2m_rsp_sim.app.sm_dp.main:app", "--host", "0.0.0.0", "--port", "8001"]