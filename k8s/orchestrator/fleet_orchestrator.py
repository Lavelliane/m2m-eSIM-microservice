#!/usr/bin/env python3
"""
fleet_orchestrator.py - M2M RSP eUICC Fleet Orchestrator

Orchestrator for realistic M2M RSP eUICC fleet simulation. Each eUICC handles
ONE provisioning session at a time, mimicking real IoT device behavior.
"""

import asyncio
import aiohttp
import argparse
import json
import csv
import time
import logging
import os
from datetime import datetime
from typing import List, Dict, Any
from kubernetes import client, config as k8s_config
from kubernetes.client.rest import ApiException

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s [%(levelname)s] %(name)s: %(message)s',
    datefmt='%Y-%m-%d %H:%M:%S'
)
logger = logging.getLogger(__name__)


class EuiccFleetOrchestrator:
    """Orchestrator for managing eUICC fleet provisioning simulations."""

    def __init__(self, namespace: str = "m2m-rsp-sim"):
        self.namespace = namespace
        try:
            k8s_config.load_incluster_config()
            logger.info("Loaded in-cluster Kubernetes config")
        except k8s_config.ConfigException:
            k8s_config.load_kube_config()
            logger.info("Loaded kubeconfig for Kubernetes access")
        
        self.v1 = client.CoreV1Api()
        self.custom_api = client.CustomObjectsApi()
        self.results = []
        self.metrics_available = self._check_metrics_available()
    
    def _check_metrics_available(self) -> bool:
        """Check if metrics-server is available."""
        try:
            self.custom_api.list_cluster_custom_object(
                group="metrics.k8s.io",
                version="v1beta1",
                plural="nodes",
                limit=1
            )
            logger.info("Metrics API available")
            return True
        except ApiException:
            logger.warning("Metrics API not available - resource metrics will not be collected")
            return False
    
    def _get_pod_metrics(self, pod_name: str) -> Dict[str, Any]:
        """Get current CPU and memory usage for a pod."""
        if not self.metrics_available:
            return {"cpu_millicores": None, "memory_bytes": None}
        
        try:
            metrics = self.custom_api.get_namespaced_custom_object(
                group="metrics.k8s.io",
                version="v1beta1",
                namespace=self.namespace,
                plural="pods",
                name=pod_name
            )
            
            # Parse CPU (e.g., "50m" or "0.5")
            cpu_str = metrics['containers'][0]['usage']['cpu']
            if cpu_str.endswith('n'):
                cpu_millicores = int(cpu_str[:-1]) / 1_000_000
            elif cpu_str.endswith('u'):
                cpu_millicores = int(cpu_str[:-1]) / 1_000
            elif cpu_str.endswith('m'):
                cpu_millicores = int(cpu_str[:-1])
            else:
                cpu_millicores = int(float(cpu_str) * 1000)
            
            # Parse memory (e.g., "128Ki" or "1Mi")
            mem_str = metrics['containers'][0]['usage']['memory']
            if mem_str.endswith('Ki'):
                memory_bytes = int(mem_str[:-2]) * 1024
            elif mem_str.endswith('Mi'):
                memory_bytes = int(mem_str[:-2]) * 1024 * 1024
            elif mem_str.endswith('Gi'):
                memory_bytes = int(mem_str[:-2]) * 1024 * 1024 * 1024
            else:
                memory_bytes = int(mem_str)
            
            return {
                "cpu_millicores": round(cpu_millicores, 2),
                "memory_bytes": memory_bytes,
                "memory_mb": round(memory_bytes / (1024 * 1024), 2)
            }
        except Exception as e:
            logger.debug(f"Failed to get metrics for {pod_name}: {e}")
            return {"cpu_millicores": None, "memory_bytes": None, "memory_mb": None}
    
    def discover_euicc_pods(self) -> List[Dict[str, str]]:
        """Discover all running eUICC pods."""
        logger.info(f"Discovering eUICC pods in namespace '{self.namespace}'...")
        pods = self.v1.list_namespaced_pod(
            namespace=self.namespace,
            label_selector="app=euicc"
        )
        
        euicc_list = []
        for pod in pods.items:
            if pod.status.phase == "Running" and pod.status.pod_ip:
                ordinal = pod.metadata.name.split('-')[-1] if '-' in pod.metadata.name else "0"
                euicc_list.append({
                    "name": pod.metadata.name,
                    "ip": pod.status.pod_ip,
                    "ordinal": ordinal
                })
        
        logger.info(f"Discovered {len(euicc_list)} running eUICC pods")
        return euicc_list
    
    async def provision_profile(
        self,
        euicc: Dict[str, str],
        use_pfs: bool = False,
        timeout: int = 30
    ) -> Dict[str, Any]:
        """Run a complete provisioning flow on a single eUICC."""
        euicc_url = f"http://{euicc['ip']}:8003"
        start_time = time.time()
        
        # Get initial resource metrics
        metrics_start = self._get_pod_metrics(euicc["name"])
        
        result = {
            "euicc_name": euicc["name"],
            "euicc_ip": euicc["ip"],
            "euicc_ordinal": euicc["ordinal"],
            "status": "unknown",
            "error": None,
            "session_id": None,
            "start_time": start_time,
            "phase_timings": {},
            "cpu_millicores_start": metrics_start.get("cpu_millicores"),
            "memory_mb_start": metrics_start.get("memory_mb")
        }
        
        try:
            timeout_config = aiohttp.ClientTimeout(total=timeout)
            async with aiohttp.ClientSession(timeout=timeout_config) as session:
                # Phase 1: ES3
                phase_start = time.time()
                async with session.post(
                    f"{euicc_url}/session/start",
                    json={"use_pfs": use_pfs}
                ) as resp:
                    if resp.status != 200:
                        raise Exception(f"ES3 failed with status {resp.status}")
                    data = await resp.json()
                    result["session_id"] = data.get("session_id")
                    result["phase_timings"]["es3"] = time.time() - phase_start
                
                # Phase 2: ES8
                phase_start = time.time()
                async with session.post(
                    f"{euicc_url}/profile/download",
                    json={"session_id": result["session_id"]}
                ) as resp:
                    if resp.status != 200:
                        raise Exception(f"ES8 failed with status {resp.status}")
                    await resp.json()
                    result["phase_timings"]["es8"] = time.time() - phase_start
                
                # Phase 3: Activate
                phase_start = time.time()
                async with session.post(
                    f"{euicc_url}/profile/activate",
                    json={"session_id": result["session_id"], "profile_id": "default"}
                ) as resp:
                    if resp.status != 200:
                        raise Exception(f"Activate failed with status {resp.status}")
                    await resp.json()
                    result["phase_timings"]["activate"] = time.time() - phase_start
                
                result["status"] = "success"
                result["duration"] = time.time() - start_time
                
                # Get final resource metrics
                metrics_end = self._get_pod_metrics(euicc["name"])
                result["cpu_millicores_end"] = metrics_end.get("cpu_millicores")
                result["memory_mb_end"] = metrics_end.get("memory_mb")
        
        except asyncio.TimeoutError:
            result["status"] = "timeout"
            result["error"] = f"Timeout after {timeout}s"
            result["duration"] = time.time() - start_time
            metrics_end = self._get_pod_metrics(euicc["name"])
            result["cpu_millicores_end"] = metrics_end.get("cpu_millicores")
            result["memory_mb_end"] = metrics_end.get("memory_mb")
            logger.warning(f"[{euicc['name']}] TIMEOUT after {timeout}s (CPU: {result['cpu_millicores_end']}m, Mem: {result['memory_mb_end']}MB)")
        
        except aiohttp.ClientError as e:
            result["status"] = "network_error"
            result["error"] = f"Network error: {str(e)}"
            result["duration"] = time.time() - start_time
            metrics_end = self._get_pod_metrics(euicc["name"])
            result["cpu_millicores_end"] = metrics_end.get("cpu_millicores")
            result["memory_mb_end"] = metrics_end.get("memory_mb")
            logger.warning(f"[{euicc['name']}] NETWORK ERROR: {str(e)} (CPU: {result['cpu_millicores_end']}m, Mem: {result['memory_mb_end']}MB)")
        
        except Exception as e:
            result["status"] = "error"
            result["error"] = str(e)
            result["duration"] = time.time() - start_time
            metrics_end = self._get_pod_metrics(euicc["name"])
            result["cpu_millicores_end"] = metrics_end.get("cpu_millicores")
            result["memory_mb_end"] = metrics_end.get("memory_mb")
            logger.warning(f"[{euicc['name']}] ERROR: {str(e)} (CPU: {result['cpu_millicores_end']}m, Mem: {result['memory_mb_end']}MB)")
        
        return result
    
    async def run_simulation(
        self,
        iterations: int = 10,
        use_pfs: bool = False,
        inter_iteration_delay: float = 1.0,
        timeout: int = 15  # Reduced from 30s to expose resource constraints faster
    ) -> List[Dict[str, Any]]:
        """Run the full simulation across all eUICC pods."""
        euicc_list = self.discover_euicc_pods()
        
        if not euicc_list:
            logger.error("No eUICC pods found!")
            return []
        
        logger.info(f"Starting simulation: {iterations} iterations × {len(euicc_list)} eUICCs")
        logger.info(f"Crypto: {'PFS (DHE)' if use_pfs else 'PSK'}")
        
        all_results = []
        
        for iteration in range(1, iterations + 1):
            logger.info(f"\nIteration {iteration}/{iterations}")
            iteration_start = time.time()
            
            tasks = [self.provision_profile(euicc, use_pfs, timeout) for euicc in euicc_list]
            iteration_results = await asyncio.gather(*tasks)
            
            for res in iteration_results:
                res["iteration"] = iteration
                all_results.append(res)
            
            success = sum(1 for r in iteration_results if r["status"] == "success")
            failed = len(iteration_results) - success
            timeout_count = sum(1 for r in iteration_results if r["status"] == "timeout")
            error_count = sum(1 for r in iteration_results if r["status"] in ["error", "network_error"])
            
            logger.info(f"Complete: {success}/{len(iteration_results)} success, {failed} failed (timeout: {timeout_count}, error: {error_count}) in {time.time()-iteration_start:.2f}s")
            
            if iteration < iterations:
                await asyncio.sleep(inter_iteration_delay)
        
        self.results = all_results
        return all_results
    
    def export_results(self, output_dir: str = "/data"):
        """Export results to JSON and CSV."""
        if not self.results:
            return
        
        os.makedirs(output_dir, exist_ok=True)
        ts = datetime.now().strftime("%Y%m%d_%H%M%S")
        
        json_file = os.path.join(output_dir, f"fleet_results_{ts}.json")
        with open(json_file, 'w') as f:
            json.dump(self.results, f, indent=2)
        logger.info(f"Exported to {json_file}")
        
        csv_file = os.path.join(output_dir, f"fleet_summary_{ts}.csv")
        with open(csv_file, 'w', newline='') as f:
            writer = csv.DictWriter(f, fieldnames=[
                "iteration", "euicc_name", "status", "duration",
                "es3_time", "es8_time", "activate_time",
                "cpu_millicores_start", "cpu_millicores_end",
                "memory_mb_start", "memory_mb_end",
                "error"
            ])
            writer.writeheader()
            for res in self.results:
                writer.writerow({
                    "iteration": res.get("iteration"),
                    "euicc_name": res["euicc_name"],
                    "status": res["status"],
                    "duration": f"{res.get('duration', 0):.3f}",
                    "es3_time": f"{res['phase_timings'].get('es3', 0):.3f}",
                    "es8_time": f"{res['phase_timings'].get('es8', 0):.3f}",
                    "activate_time": f"{res['phase_timings'].get('activate', 0):.3f}",
                    "cpu_millicores_start": res.get("cpu_millicores_start", ""),
                    "cpu_millicores_end": res.get("cpu_millicores_end", ""),
                    "memory_mb_start": res.get("memory_mb_start", ""),
                    "memory_mb_end": res.get("memory_mb_end", ""),
                    "error": res.get("error", "")
                })
        logger.info(f"Exported to {csv_file}")
        self.print_statistics()
    
    def print_statistics(self):
        """Print aggregate statistics."""
        total = len(self.results)
        success = sum(1 for r in self.results if r["status"] == "success")
        timeout = sum(1 for r in self.results if r["status"] == "timeout")
        network_error = sum(1 for r in self.results if r["status"] == "network_error")
        error = sum(1 for r in self.results if r["status"] == "error")
        
        success_res = [r for r in self.results if r["status"] == "success"]
        failed_res = [r for r in self.results if r["status"] != "success"]
        
        if success_res:
            durs = [r["duration"] for r in success_res]
            avg, mn, mx = sum(durs)/len(durs), min(durs), max(durs)
        else:
            avg = mn = mx = 0
        
        logger.info(f"\nSTATISTICS:")
        logger.info(f"Total: {total}, Success: {success} ({100*success/total:.1f}%)")
        logger.info(f"Failures: {len(failed_res)} (Timeout: {timeout}, Network: {network_error}, Error: {error})")
        if success_res:
            logger.info(f"Success Duration: avg={avg:.2f}s, min={mn:.2f}s, max={mx:.2f}s")
        
        # Log sample failures for debugging
        if failed_res:
            logger.info(f"\nSample Failures (first 5):")
            for i, res in enumerate(failed_res[:5], 1):
                logger.info(f"  {i}. [{res['euicc_name']}] {res['status']}: {res.get('error', 'Unknown')}")


def main():
    parser = argparse.ArgumentParser(description="M2M RSP eUICC Fleet Orchestrator")
    parser.add_argument('--namespace', default=os.getenv('K8S_NAMESPACE', 'm2m-rsp-sim'))
    parser.add_argument('--iterations', type=int, default=int(os.getenv('ITERATIONS', '10')))
    parser.add_argument('--use-pfs', choices=['true', 'false'], default=os.getenv('USE_PFS', 'false'))
    parser.add_argument('--output', default=os.getenv('OUTPUT_DIR', '/data'))
    parser.add_argument('--delay', type=float, default=float(os.getenv('DELAY', '1.0')))
    parser.add_argument('--timeout', type=int, default=int(os.getenv('TIMEOUT', '15')), help='Timeout per provisioning attempt (seconds)')
    args = parser.parse_args()
    
    use_pfs = args.use_pfs == 'true'
    orchestrator = EuiccFleetOrchestrator(args.namespace)
    
    logger.info(f"Configuration: iterations={args.iterations}, timeout={args.timeout}s, use_pfs={use_pfs}")
    
    asyncio.run(orchestrator.run_simulation(args.iterations, use_pfs, args.delay, args.timeout))
    orchestrator.export_results(args.output)


if __name__ == "__main__":
    main()
