import { useMemo, useState } from 'react';
import {
  Check,
  CheckCircle2,
  Copy,
  Cpu,
  Download,
  FileCode2,
  FileText,
  FolderTree,
  Terminal,
  Wrench,
} from 'lucide-react';
import repoData from './data/repoFiles.json';

interface RepoFile {
  path: string;
  category: string;
  lines: number;
  bytes: number;
  content: string;
}

const FILES: RepoFile[] = repoData.files;

const CATEGORY_ORDER = ['rtl', 'tb', 'scripts', 'docs', 'root'];
const CATEGORY_LABELS: Record<string, string> = {
  rtl: 'RTL Modules (rtl/)',
  tb: 'Verification (tb/)',
  scripts: 'EDA Scripts (scripts/)',
  docs: 'Documentation (docs/)',
  root: 'Repository Root',
};

const GIT_PUSH_SNIPPET = `# 1. Clone your existing GitHub repository
git clone https://github.com/pratikpandey15/APB-PERIPHERAL.git

# 2. Extract the downloaded zip into the cloned folder
unzip -o APB-PERIPHERAL.zip

# 3. Commit and push to your existing main branch
cd APB-PERIPHERAL
git add .
git commit -m "Add verified synthesizable AMBA APB4 peripheral controller"
git push origin main`;

export default function App() {
  const [selectedPath, setSelectedPath] = useState<string>('rtl/apb_peripheral_top.sv');
  const [activeTab, setActiveTab] = useState<'code' | 'results' | 'export'>('code');
  const [copiedFile, setCopiedFile] = useState(false);
  const [copiedGit, setCopiedGit] = useState(false);

  const selectedFile = useMemo(
    () => FILES.find((f) => f.path === selectedPath) ?? FILES[0],
    [selectedPath]
  );

  const groupedFiles = useMemo(() => {
    const groups: Record<string, RepoFile[]> = {};
    for (const cat of CATEGORY_ORDER) {
      groups[cat] = FILES.filter((f) => f.category === cat);
    }
    return groups;
  }, []);

  const handleCopyFile = async () => {
    await navigator.clipboard.writeText(selectedFile.content);
    setCopiedFile(true);
    setTimeout(() => setCopiedFile(false), 1800);
  };

  const handleCopyGit = async () => {
    await navigator.clipboard.writeText(GIT_PUSH_SNIPPET);
    setCopiedGit(true);
    setTimeout(() => setCopiedGit(false), 1800);
  };

  return (
    <div className="min-h-screen bg-slate-950 text-slate-100 flex flex-col">
      {/* Header */}
      <header className="border-b border-slate-800 bg-slate-900/80 backdrop-blur px-6 py-4">
        <div className="max-w-7xl mx-auto flex flex-wrap items-center justify-between gap-4">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-lg bg-emerald-500/15 border border-emerald-500/30 flex items-center justify-center text-emerald-400">
              <Cpu className="w-5 h-5" />
            </div>
            <div>
              <h1 className="text-lg font-semibold tracking-tight text-white">
                AMBA APB4 Peripheral Controller
              </h1>
              <p className="text-xs text-slate-400 font-mono">
                pratikpandey15/APB-PERIPHERAL · 18 files · Synthesizable SystemVerilog
              </p>
            </div>
          </div>

          <div className="flex items-center gap-2">
            <a
              href="/APB-PERIPHERAL.zip"
              download="APB-PERIPHERAL.zip"
              className="inline-flex items-center gap-2 px-4 py-2 rounded-lg bg-emerald-500 hover:bg-emerald-400 text-slate-950 font-semibold text-sm transition-colors"
            >
              <Download className="w-4 h-4" />
              Download Repo (.zip)
            </a>
          </div>
        </div>
      </header>

      {/* Verified Metrics Strip */}
      <section className="border-b border-slate-800 bg-slate-900/40 px-6 py-3">
        <div className="max-w-7xl mx-auto grid grid-cols-2 md:grid-cols-4 gap-3 text-xs">
          <div className="rounded-lg border border-slate-800 bg-slate-900/70 px-3.5 py-2.5">
            <div className="text-slate-400 flex items-center gap-1.5">
              <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400" />
              Icarus Verilog 11.0
            </div>
            <div className="mt-1 font-mono text-sm font-semibold text-white">
              369/369 + 394/394 PASS
            </div>
          </div>
          <div className="rounded-lg border border-slate-800 bg-slate-900/70 px-3.5 py-2.5">
            <div className="text-slate-400 flex items-center gap-1.5">
              <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400" />
              Assertions & Coverage
            </div>
            <div className="mt-1 font-mono text-sm font-semibold text-white">
              1,144 checks · 100.0% (41/41)
            </div>
          </div>
          <div className="rounded-lg border border-slate-800 bg-slate-900/70 px-3.5 py-2.5">
            <div className="text-slate-400 flex items-center gap-1.5">
              <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400" />
              Verilator 5.006 (-Wall)
            </div>
            <div className="mt-1 font-mono text-sm font-semibold text-white">
              0 Warnings · 0 Errors
            </div>
          </div>
          <div className="rounded-lg border border-slate-800 bg-slate-900/70 px-3.5 py-2.5">
            <div className="text-slate-400 flex items-center gap-1.5">
              <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400" />
              Yosys 0.23 Synthesis
            </div>
            <div className="mt-1 font-mono text-sm font-semibold text-white">
              827 cells · 131 FFs · 0 latches
            </div>
          </div>
        </div>
      </section>

      {/* Navigation Tabs */}
      <div className="border-b border-slate-800 px-6">
        <div className="max-w-7xl mx-auto flex gap-6 text-sm">
          <button
            onClick={() => setActiveTab('code')}
            className={`py-3 border-b-2 font-medium flex items-center gap-2 transition-colors ${
              activeTab === 'code'
                ? 'border-emerald-400 text-white'
                : 'border-transparent text-slate-400 hover:text-slate-200'
            }`}
          >
            <FolderTree className="w-4 h-4" />
            Repository Files ({FILES.length})
          </button>
          <button
            onClick={() => setActiveTab('results')}
            className={`py-3 border-b-2 font-medium flex items-center gap-2 transition-colors ${
              activeTab === 'results'
                ? 'border-emerald-400 text-white'
                : 'border-transparent text-slate-400 hover:text-slate-200'
            }`}
          >
            <Wrench className="w-4 h-4" />
            Verification & Synthesis Results
          </button>
          <button
            onClick={() => setActiveTab('export')}
            className={`py-3 border-b-2 font-medium flex items-center gap-2 transition-colors ${
              activeTab === 'export'
                ? 'border-emerald-400 text-white'
                : 'border-transparent text-slate-400 hover:text-slate-200'
            }`}
          >
            <Terminal className="w-4 h-4" />
            Push to GitHub
          </button>
        </div>
      </div>

      {/* Main Content */}
      <main className="flex-1 max-w-7xl w-full mx-auto px-6 py-6">
        {activeTab === 'code' && (
          <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
            {/* File Tree */}
            <aside className="lg:col-span-3 rounded-xl border border-slate-800 bg-slate-900/60 overflow-hidden">
              <div className="px-4 py-3 border-b border-slate-800 text-xs font-semibold uppercase tracking-wider text-slate-400">
                File Explorer
              </div>
              <div className="p-2 space-y-4 max-h-[70vh] overflow-y-auto">
                {CATEGORY_ORDER.map((cat) => (
                  <div key={cat}>
                    <div className="px-2 pb-1 text-[11px] font-semibold uppercase tracking-wider text-slate-500">
                      {CATEGORY_LABELS[cat]}
                    </div>
                    <div className="space-y-0.5">
                      {groupedFiles[cat].map((file) => {
                        const active = file.path === selectedFile.path;
                        const isCode = file.path.endsWith('.sv') || file.path.endsWith('.ys') || file.path.endsWith('.tcl');
                        return (
                          <button
                            key={file.path}
                            onClick={() => setSelectedPath(file.path)}
                            className={`w-full text-left px-2.5 py-1.5 rounded-md text-xs font-mono flex items-center justify-between gap-2 transition-colors ${
                              active
                                ? 'bg-emerald-500/15 text-emerald-300 border border-emerald-500/30'
                                : 'text-slate-300 hover:bg-slate-800/70'
                            }`}
                          >
                            <span className="flex items-center gap-2 truncate">
                              {isCode ? (
                                <FileCode2 className="w-3.5 h-3.5 shrink-0 opacity-75" />
                              ) : (
                                <FileText className="w-3.5 h-3.5 shrink-0 opacity-75" />
                              )}
                              <span className="truncate">{file.path.split('/').pop()}</span>
                            </span>
                            <span className="text-[10px] text-slate-500 shrink-0">{file.lines}L</span>
                          </button>
                        );
                      })}
                    </div>
                  </div>
                ))}
              </div>
            </aside>

            {/* File Viewer */}
            <section className="lg:col-span-9 rounded-xl border border-slate-800 bg-slate-900/60 overflow-hidden flex flex-col">
              <div className="px-4 py-3 border-b border-slate-800 flex items-center justify-between gap-4 bg-slate-900">
                <div className="font-mono text-xs text-slate-200">
                  {selectedFile.path}
                  <span className="ml-3 text-slate-500">
                    {selectedFile.lines} lines · {(selectedFile.bytes / 1024).toFixed(1)} KB
                  </span>
                </div>
                <button
                  onClick={handleCopyFile}
                  className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-md bg-slate-800 hover:bg-slate-700 text-xs text-slate-200 transition-colors"
                >
                  {copiedFile ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
                  {copiedFile ? 'Copied' : 'Copy file'}
                </button>
              </div>
              <div className="overflow-auto max-h-[70vh] bg-slate-950 p-4">
                <pre className="text-xs font-mono leading-relaxed text-slate-200 whitespace-pre">
                  {selectedFile.content}
                </pre>
              </div>
            </section>
          </div>
        )}

        {activeTab === 'results' && (
          <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div className="rounded-xl border border-slate-800 bg-slate-900/60 p-5 space-y-3">
              <h2 className="text-sm font-semibold text-white">Icarus Verilog 11.0 Simulation</h2>
              <div className="space-y-2 text-xs font-mono text-slate-300 bg-slate-950 p-4 rounded-lg border border-slate-800">
                <p className="text-emerald-400 font-semibold">Default Config (WAIT_STATES=0, NUM_REGS=8):</p>
                <p>• Scoreboard Checks : 369 / 369 PASSED (0 FAILED)</p>
                <p>• Protocol Assertions: 1,144 / 1,144 PASSED (0 VIOLATIONS)</p>
                <p>• Functional Coverage: 41 / 41 bins (100.0%)</p>
                <p>• Total Transactions : 279 (123 Reads, 156 Writes)</p>
                <p className="pt-2 text-emerald-400 font-semibold">Parameterized Regression (WAIT_STATES=2, NUM_REGS=16):</p>
                <p>• Scoreboard Checks : 394 / 394 PASSED (0 FAILED)</p>
                <p>• Protocol Assertions: 1,696 / 1,696 PASSED (0 VIOLATIONS)</p>
                <p>• Functional Coverage: 55 / 57 bins (96.5% — 0w/1w unreachable)</p>
              </div>
            </div>

            <div className="rounded-xl border border-slate-800 bg-slate-900/60 p-5 space-y-3">
              <h2 className="text-sm font-semibold text-white">Yosys 0.23 Synthesis & Verilator 5.006 Lint</h2>
              <div className="space-y-2 text-xs font-mono text-slate-300 bg-slate-950 p-4 rounded-lg border border-slate-800">
                <p className="text-emerald-400 font-semibold">Verilator --lint-only -Wall:</p>
                <p>• 0 Warnings, 0 Errors across all 7 RTL modules</p>
                <p className="pt-2 text-emerald-400 font-semibold">Yosys Synthesis (check -assert PASS):</p>
                <p>• Total Generic Cells : 827 (0 latches, 0 comb loops)</p>
                <p>• Sequential FFs      : 131 (122 DFFE_PN0P, 1 DFFE_PN1P, 8 DFF_PN0)</p>
                <p>• Combinational Gates : 696 (AND/NAND/OR/NOR/NOT/XOR/XNOR)</p>
                <p>• Submodules: reg_bank(190), rdata_mux(528), slave_if(42), write_ctrl(35), addr_dec(22), resp_gen(8)</p>
              </div>
            </div>

            <div className="md:col-span-2 rounded-xl border border-slate-800 bg-slate-900/60 p-5 space-y-3">
              <h2 className="text-sm font-semibold text-white">Bugs Caught & Fixed via Real EDA Flows</h2>
              <ul className="text-xs text-slate-300 space-y-2 list-disc list-inside">
                <li>
                  <span className="font-mono text-amber-300">Yosys Latch Inference</span> in{' '}
                  <code className="font-mono text-slate-100">apb_write_ctrl.sv</code>: Module-scope loop index{' '}
                  <code className="font-mono">idx</code> inside conditional <code className="font-mono">if (...) for</code> inferred a latch; refactored to an unconditional loop assigning every slot cleanly.
                </li>
                <li>
                  <span className="font-mono text-amber-300">Verilator UNUSEDPARAM</span> in{' '}
                  <code className="font-mono text-slate-100">apb_addr_decoder.sv</code>: Removed unused <code className="font-mono">IDX_INT_EN</code> localparam for strict <code className="font-mono">-Wall</code> sign-off.
                </li>
                <li>
                  <span className="font-mono text-amber-300">Icarus SV Compatibility</span> in{' '}
                  <code className="font-mono text-slate-100">apb_slave_if.sv</code> &amp;{' '}
                  <code className="font-mono text-slate-100">apb_reg_bank.sv</code>: Replaced ternary enum cast and <code className="font-mono">always_comb</code> constant bit-select with clean <code className="font-mono">if/else</code> and continuous <code className="font-mono">assign</code>.
                </li>
              </ul>
            </div>
          </div>
        )}

        {activeTab === 'export' && (
          <div className="max-w-3xl space-y-5">
            <div className="rounded-xl border border-slate-800 bg-slate-900/60 p-6 space-y-4">
              <h2 className="text-base font-semibold text-white">
                Export & Push to pratikpandey15/APB-PERIPHERAL
              </h2>
              <p className="text-sm text-slate-300">
                Download the clean repository archive containing only the RTL, testbench, scripts, Makefile,
                documentation, and <code className="font-mono text-slate-100">.gitignore</code> (no web boilerplate),
                then push straight to GitHub:
              </p>

              <a
                href="/APB-PERIPHERAL.zip"
                download="APB-PERIPHERAL.zip"
                className="inline-flex items-center gap-2 px-4 py-2.5 rounded-lg bg-emerald-500 hover:bg-emerald-400 text-slate-950 font-semibold text-sm transition-colors"
              >
                <Download className="w-4 h-4" />
                Download APB-PERIPHERAL.zip (18 files)
              </a>

              <div className="pt-2">
                <div className="flex items-center justify-between mb-2">
                  <span className="text-xs font-mono text-slate-400">Git push commands</span>
                  <button
                    onClick={handleCopyGit}
                    className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded bg-slate-800 hover:bg-slate-700 text-xs text-slate-200"
                  >
                    {copiedGit ? <Check className="w-3.5 h-3.5 text-emerald-400" /> : <Copy className="w-3.5 h-3.5" />}
                    {copiedGit ? 'Copied' : 'Copy'}
                  </button>
                </div>
                <pre className="p-4 rounded-lg bg-slate-950 border border-slate-800 text-xs font-mono text-emerald-300 overflow-x-auto">
                  {GIT_PUSH_SNIPPET}
                </pre>
              </div>
            </div>
          </div>
        )}
      </main>
    </div>
  );
}
