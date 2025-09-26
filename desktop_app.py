"""
desktop_app.py
----------------

A simple desktop application for orchestrating experiments with the
M2M RSP simulator.  This GUI provides an interface to select
cryptographic variants, network profiles, hardware profiles and load
parameters, then invokes the underlying ``test_runner.sh`` script to
execute the experiment.  Results are saved into the ``data/`` folder
within this repository.  The application is deliberately minimal and
has no external dependencies beyond the Python standard library.

Usage:
    python3 desktop_app.py

Note: Depending on your operating system you may need to run this
program from a terminal with appropriate permissions.  Network
emulation profiles (nb-iot or lte) require ``sudo`` privileges to
apply ``tc netem`` settings; if you select those profiles but do
not have sufficient privileges the script will exit with an error.

The GUI runs the long‑running shell script in a background thread so
that the interface remains responsive.  Output from the script is
captured and displayed in a scrollable text area.

"""

import os
import subprocess
import threading
import tkinter as tk
from tkinter import ttk, messagebox, scrolledtext


class RSPTestApp(tk.Tk):
    """Main window for the M2M RSP experiment controller."""

    def __init__(self):
        super().__init__()
        self.title("M2M RSP Simulator Controller")
        self.geometry("600x500")

        # Determine repository root (the directory containing this file)
        self.repo_dir = os.path.dirname(os.path.abspath(__file__))

        # Variables bound to the form controls
        self.variant_var = tk.StringVar(value="psk")
        self.profile_var = tk.StringVar(value="none")
        self.hardware_var = tk.StringVar(value="C")
        self.vus_var = tk.StringVar(value="10")
        self.duration_var = tk.StringVar(value="30s")

        # Build the form
        form_frame = ttk.Frame(self)
        form_frame.pack(padx=10, pady=10, fill=tk.X)

        # Variant selection
        ttk.Label(form_frame, text="Cryptographic variant:").grid(row=0, column=0, sticky=tk.W, pady=2)
        variant_combo = ttk.Combobox(form_frame, textvariable=self.variant_var, state="readonly", values=("psk", "dhe"))
        variant_combo.grid(row=0, column=1, sticky=tk.W, pady=2)

        # Profile selection
        ttk.Label(form_frame, text="Network profile:").grid(row=1, column=0, sticky=tk.W, pady=2)
        profile_combo = ttk.Combobox(form_frame, textvariable=self.profile_var, state="readonly", values=("none", "nb-iot", "lte"))
        profile_combo.grid(row=1, column=1, sticky=tk.W, pady=2)

        # Hardware selection
        ttk.Label(form_frame, text="Hardware profile:").grid(row=2, column=0, sticky=tk.W, pady=2)
        hardware_combo = ttk.Combobox(form_frame, textvariable=self.hardware_var, state="readonly", values=("A", "B", "C", "D"))
        hardware_combo.grid(row=2, column=1, sticky=tk.W, pady=2)

        # Virtual users input
        ttk.Label(form_frame, text="Virtual users (VUs):").grid(row=3, column=0, sticky=tk.W, pady=2)
        vus_entry = ttk.Entry(form_frame, textvariable=self.vus_var)
        vus_entry.grid(row=3, column=1, sticky=tk.W, pady=2)

        # Duration input
        ttk.Label(form_frame, text="Duration (e.g. 30s, 1m):").grid(row=4, column=0, sticky=tk.W, pady=2)
        duration_entry = ttk.Entry(form_frame, textvariable=self.duration_var)
        duration_entry.grid(row=4, column=1, sticky=tk.W, pady=2)

        # Options for existing service usage
        # When selected, the test runner will skip starting services and/or tearing them down.
        # By default these options are enabled to support workflows where the user has
        # already brought up the docker‑compose stack manually via `docker compose up`.
        self.skip_start_var = tk.BooleanVar(value=True)
        self.no_teardown_var = tk.BooleanVar(value=True)
        ttk.Checkbutton(form_frame, text="Use existing services (skip start)", variable=self.skip_start_var).grid(row=5, column=0, columnspan=2, sticky=tk.W, pady=2)
        ttk.Checkbutton(form_frame, text="Keep services running (no teardown)", variable=self.no_teardown_var).grid(row=6, column=0, columnspan=2, sticky=tk.W, pady=2)

        # Run button
        self.run_button = ttk.Button(form_frame, text="Run Test", command=self.run_test)
        self.run_button.grid(row=7, column=0, columnspan=2, pady=10)

        # Text area for output
        self.output_text = scrolledtext.ScrolledText(self, height=20, wrap=tk.WORD, state="disabled")
        self.output_text.pack(padx=10, pady=10, fill=tk.BOTH, expand=True)

    def append_output(self, line: str):
        """Append a line to the output text widget."""
        self.output_text.configure(state="normal")
        self.output_text.insert(tk.END, line + "\n")
        self.output_text.see(tk.END)
        self.output_text.configure(state="disabled")

    def run_test(self):
        """Handle the Run Test button click."""
        # Validate numeric VUs
        try:
            vus_int = int(self.vus_var.get())
            if vus_int <= 0:
                raise ValueError
        except ValueError:
            messagebox.showerror("Invalid input", "Virtual users must be a positive integer.")
            return

        duration = self.duration_var.get().strip()
        if not duration:
            messagebox.showerror("Invalid input", "Duration cannot be empty.")
            return

        # Build command arguments
        args = [
            "bash",
            os.path.join(self.repo_dir, "scripts", "test_runner.sh"),
            "--variant", self.variant_var.get(),
            "--profile", self.profile_var.get(),
            "--hardware", self.hardware_var.get(),
            "--vus", str(vus_int),
            "--duration", duration,
        ]
        # Append flags for skipping service start or teardown depending on the checkboxes
        if self.skip_start_var.get():
            args.append("--skip-start")
        if self.no_teardown_var.get():
            args.append("--no-teardown")

        self.run_button.configure(state="disabled")
        self.append_output(f"\n[INFO] Running test with args: {' '.join(args[2:])}\nThis may take a while...\n")

        # Launch the process in a separate thread
        def run():
            try:
                process = subprocess.Popen(args, cwd=self.repo_dir, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                # Read output line by line
                for line in process.stdout:
                    self.append_output(line.rstrip())
                process.wait()
                retcode = process.returncode
                if retcode == 0:
                    self.append_output("[SUCCESS] Test completed successfully.\n")
                else:
                    self.append_output(f"[ERROR] Test exited with code {retcode}.\n")
            except FileNotFoundError:
                self.append_output("[ERROR] Could not find test_runner.sh. Ensure you are running from within the m2m_rsp_sim directory.\n")
            except Exception as exc:
                self.append_output(f"[EXCEPTION] {exc}\n")
            finally:
                self.run_button.configure(state="normal")

        threading.Thread(target=run, daemon=True).start()


if __name__ == "__main__":
    app = RSPTestApp()
    app.mainloop()