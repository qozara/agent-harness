#!/usr/bin/env node
/**
 * deps-graph.mjs — Zero-dependency workspace DAG planner, manifest bumper,
 * and structured escalation reporter for deps-maintain.sh.
 */

import fs from 'node:fs';
import path from 'node:path';

function readJson(filePath) {
  return JSON.parse(fs.readFileSync(filePath, 'utf8'));
}

function detectIndent(raw) {
  const match = raw.match(/\n([ \t]+)"/);
  return match ? match[1] : '  ';
}

function writeJsonPreservingIndent(filePath, obj) {
  const original = fs.readFileSync(filePath, 'utf8');
  const indent = detectIndent(original);
  const trailingNewline = original.endsWith('\n') ? '\n' : '';
  const serialized = JSON.stringify(obj, null, indent) + trailingNewline;
  if (serialized !== original) {
    fs.writeFileSync(filePath, serialized, 'utf8');
    return true;
  }
  return false;
}

function expandWorkspaces(repoDir, rootPkg) {
  const patterns = Array.isArray(rootPkg.workspaces)
    ? rootPkg.workspaces
    : Array.isArray(rootPkg.workspaces?.packages)
      ? rootPkg.workspaces.packages
      : [];
  const results = [];
  const seen = new Set();

  for (const pattern of patterns) {
    if (typeof pattern !== 'string' || pattern.startsWith('!')) continue;
    const clean = pattern.replace(/\/+$/, '');
    if (clean.endsWith('/*')) {
      const parentRel = clean.slice(0, -2);
      const parentAbs = path.join(repoDir, parentRel);
      if (!fs.existsSync(parentAbs)) continue;
      for (const entry of fs.readdirSync(parentAbs, { withFileTypes: true })) {
        if (!entry.isDirectory() || entry.name.startsWith('.') || entry.name === 'node_modules') continue;
        const pkgPath = path.join(parentAbs, entry.name, 'package.json');
        if (fs.existsSync(pkgPath) && !seen.has(pkgPath)) {
          seen.add(pkgPath);
          results.push(pkgPath);
        }
      }
    } else {
      const pkgPath = path.join(repoDir, clean, 'package.json');
      if (fs.existsSync(pkgPath) && !seen.has(pkgPath)) {
        seen.add(pkgPath);
        results.push(pkgPath);
      }
    }
  }
  return results;
}

function collectRepoManifests(repoDir) {
  const rootPkgPath = path.join(repoDir, 'package.json');
  if (!fs.existsSync(rootPkgPath)) return [];
  const rootPkg = readJson(rootPkgPath);
  const wsPaths = expandWorkspaces(repoDir, rootPkg);
  const allPaths = [rootPkgPath, ...wsPaths];
  return allPaths.map((p) => ({ path: p, data: readJson(p), isRoot: p === rootPkgPath }));
}

function parseSemver(ver) {
  if (typeof ver !== 'string') return null;
  const cleaned = ver.trim().replace(/^[~^>=<\s]+/, '');
  const m = cleaned.match(/^(\d+)\.(\d+)\.(\d+)/);
  if (!m) return null;
  return {
    major: Number(m[1]),
    minor: Number(m[2]),
    patch: Number(m[3]),
    raw: `${m[1]}.${m[2]}.${m[3]}`,
  };
}

function compareSemver(a, b) {
  if (a.major !== b.major) return a.major - b.major;
  if (a.minor !== b.minor) return a.minor - b.minor;
  return a.patch - b.patch;
}

function inspectRepo(repoDir) {
  const manifests = collectRepoManifests(repoDir);
  if (manifests.length === 0) return null;
  const produced = new Map();
  const consumed = new Set();

  for (const m of manifests) {
    const pkg = m.data;
    if (pkg.name) {
      const isPublic = pkg.publishConfig?.access === 'public' || (pkg.private !== true && Boolean(pkg.publishConfig));
      produced.set(pkg.name, { name: pkg.name, version: pkg.version || '0.0.0', isPublic });
    }
    for (const sec of ['dependencies', 'devDependencies', 'optionalDependencies', 'peerDependencies']) {
      if (pkg[sec] && typeof pkg[sec] === 'object') {
        for (const dep of Object.keys(pkg[sec])) {
          consumed.add(dep);
        }
      }
    }
  }

  const publicPackages = [...produced.values()].filter((p) => p.isPublic);
  return {
    name: path.basename(repoDir),
    path: repoDir,
    produced,
    consumed,
    publicPackages,
  };
}

function cmdPlanWaves(args) {
  const targetDir = path.resolve(args[0] || '.');
  const single = args.includes('--single');

  if (single) {
    const info = inspectRepo(targetDir);
    if (!info) {
      console.log(JSON.stringify({ waves: [], skipped: [{ name: path.basename(targetDir), path: targetDir, reason: 'no package.json' }] }, null, 2));
      return;
    }
    console.log(JSON.stringify({
      waves: [[{
        name: info.name,
        path: info.path,
        publicPackages: info.publicPackages,
        dependsOn: [],
      }]],
      skipped: [],
    }, null, 2));
    return;
  }

  const entries = fs.readdirSync(targetDir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name));
  const repos = [];
  const skipped = [];

  for (const entry of entries) {
    if (!entry.isDirectory() || entry.name.startsWith('.') || entry.name === 'node_modules') continue;
    const repoPath = path.join(targetDir, entry.name);
    if (!fs.existsSync(path.join(repoPath, '.git'))) continue;
    const info = inspectRepo(repoPath);
    if (!info) {
      skipped.push({ name: entry.name, path: repoPath, reason: 'no package.json' });
      continue;
    }
    repos.push(info);
  }

  const producerToRepo = new Map();
  for (const repo of repos) {
    for (const [pkgName, meta] of repo.produced.entries()) {
      if (meta.isPublic || !producerToRepo.has(pkgName)) {
        producerToRepo.set(pkgName, repo.name);
      }
    }
  }

  const byName = new Map(repos.map((r) => [r.name, r]));
  const depsMap = new Map();
  const dependentsMap = new Map();

  for (const repo of repos) {
    depsMap.set(repo.name, new Set());
    dependentsMap.set(repo.name, new Set());
  }

  for (const repo of repos) {
    for (const dep of repo.consumed) {
      const producerRepo = producerToRepo.get(dep);
      if (producerRepo && producerRepo !== repo.name) {
        depsMap.get(repo.name).add(producerRepo);
        dependentsMap.get(producerRepo).add(repo.name);
      }
    }
  }

  const inDegree = new Map();
  for (const [name, deps] of depsMap.entries()) {
    inDegree.set(name, deps.size);
  }

  const waves = [];
  let remaining = new Set(repos.map((r) => r.name));

  while (remaining.size > 0) {
    const ready = [...remaining].filter((n) => inDegree.get(n) === 0).sort();
    if (ready.length === 0) {
      // Break dependency cycles deterministically if ever encountered
      const fallback = [...remaining].sort();
      waves.push(fallback.map((n) => {
        const r = byName.get(n);
        return { name: r.name, path: r.path, publicPackages: r.publicPackages, dependsOn: [...depsMap.get(n)].sort(), cycleFallback: true };
      }));
      break;
    }

    waves.push(ready.map((n) => {
      const r = byName.get(n);
      return { name: r.name, path: r.path, publicPackages: r.publicPackages, dependsOn: [...depsMap.get(n)].sort() };
    }));

    for (const n of ready) {
      remaining.delete(n);
      for (const depName of dependentsMap.get(n)) {
        inDegree.set(depName, inDegree.get(depName) - 1);
      }
    }
  }

  console.log(JSON.stringify({ waves, skipped }, null, 2));
}

function isNonBreakingCandidate(currentSpec, currentVer, candidateVer, hasPeerFloor) {
  if (!currentSpec || /^(\*|workspace:|file:|link:|git\+|https?:)/.test(currentSpec)) return false;
  const cur = parseSemver(currentVer || currentSpec);
  const cand = parseSemver(candidateVer);
  if (!cur || !cand) return false;
  if (compareSemver(cand, cur) <= 0) return false;
  if (hasPeerFloor && cand.major > cur.major) return false;
  if (cur.major === 0) {
    return cand.major === 0 && cand.minor === cur.minor;
  }
  return cand.major === cur.major;
}

function flattenOutdated(rawOutdated) {
  const map = new Map();
  if (!rawOutdated || typeof rawOutdated !== 'object') return map;
  for (const [name, val] of Object.entries(rawOutdated)) {
    const entries = Array.isArray(val) ? val : [val];
    for (const item of entries) {
      if (!item || typeof item !== 'object') continue;
      const existing = map.get(name) || [];
      existing.push(item);
      map.set(name, existing);
    }
  }
  return map;
}

const COMPANION_OVERRIDES = {
  vitest: ['@vitest/mocker', '@vitest/coverage-v8', '@vitest/ui'],
};

function syncOverridesObj(overridesObj, updatedVersions) {
  if (!overridesObj || typeof overridesObj !== 'object') return 0;
  const resolvedTargets = new Map(updatedVersions);
  for (const [pkg, companions] of Object.entries(COMPANION_OVERRIDES)) {
    if (updatedVersions.has(pkg)) {
      for (const comp of companions) {
        if (!resolvedTargets.has(comp)) resolvedTargets.set(comp, updatedVersions.get(pkg));
      }
    }
  }
  let count = 0;
  for (const [key, val] of Object.entries(overridesObj)) {
    if (val && typeof val === 'object' && !Array.isArray(val)) {
      count += syncOverridesObj(val, resolvedTargets);
    } else if (typeof val === 'string' && resolvedTargets.has(key)) {
      const targetVer = resolvedTargets.get(key);
      const curOvr = parseSemver(val);
      const newOvr = parseSemver(targetVer);
      if (curOvr && newOvr && curOvr.major === newOvr.major && compareSemver(newOvr, curOvr) > 0) {
        const prefix = val.startsWith('^') ? '^' : val.startsWith('~') ? '~' : '';
        const nextVal = `${prefix}${newOvr.raw}`;
        if (nextVal !== val) {
          overridesObj[key] = nextVal;
          count += 1;
        }
      }
    }
  }
  return count;
}

function cmdBumpManifests(args) {
  const repoDir = path.resolve(args[0] || '.');
  let outdatedPath = null;
  let publishedPath = null;
  let bumpPatchPublic = false;

  for (let i = 1; i < args.length; i++) {
    if (args[i] === '--outdated-json') outdatedPath = args[++i];
    else if (args[i] === '--published-json') publishedPath = args[++i];
    else if (args[i] === '--bump-patch-public') bumpPatchPublic = true;
  }

  const outdatedRaw = outdatedPath && fs.existsSync(outdatedPath)
    ? JSON.parse(fs.readFileSync(outdatedPath, 'utf8') || '{}')
    : {};
  const publishedRaw = publishedPath && fs.existsSync(publishedPath)
    ? JSON.parse(fs.readFileSync(publishedPath, 'utf8') || '{}')
    : {};

  const outdatedMap = flattenOutdated(outdatedRaw);
  const manifests = collectRepoManifests(repoDir);

  // Gather peerDependencies across all workspaces in this repo to protect compatibility floor testing
  const peerDeps = new Set();
  for (const m of manifests) {
    if (m.data.peerDependencies && typeof m.data.peerDependencies === 'object') {
      for (const dep of Object.keys(m.data.peerDependencies)) {
        peerDeps.add(dep);
      }
    }
  }

  const updatedVersions = new Map();
  const changes = [];

  for (const m of manifests) {
    for (const sec of ['dependencies', 'devDependencies']) {
      const deps = m.data[sec];
      if (!deps || typeof deps !== 'object') continue;
      for (const [depName, spec] of Object.entries(deps)) {
        const hasPeerFloor = peerDeps.has(depName);

        // 1. Apply upstream published workspace package bumps if newer non-breaking
        if (publishedRaw[depName]) {
          const pubVer = String(publishedRaw[depName]);
          if (isNonBreakingCandidate(spec, spec, pubVer, false)) {
            const nextSpec = `^${parseSemver(pubVer).raw}`;
            if (nextSpec !== spec) {
              deps[depName] = nextSpec;
              updatedVersions.set(depName, parseSemver(pubVer).raw);
              changes.push({ file: path.relative(repoDir, m.path), dep: depName, from: spec, to: nextSpec });
              continue;
            }
          }
        }

        // 2. Apply non-breaking outdated upgrades
        const candidates = outdatedMap.get(depName);
        if (!candidates || candidates.length === 0) continue;

        let bestCand = null;
        let currentBase = spec;
        for (const item of candidates) {
          if (item.current) currentBase = item.current;
          for (const field of ['latest', 'wanted']) {
            const candStr = item[field];
            if (!candStr) continue;
            if (isNonBreakingCandidate(spec, currentBase, candStr, hasPeerFloor)) {
              const parsed = parseSemver(candStr);
              if (!bestCand || compareSemver(parsed, bestCand) > 0) {
                bestCand = parsed;
              }
            }
          }
        }

        if (bestCand) {
          const nextSpec = spec.startsWith('~') ? `~${bestCand.raw}` : `^${bestCand.raw}`;
          if (nextSpec !== spec) {
            deps[depName] = nextSpec;
            updatedVersions.set(depName, bestCand.raw);
            changes.push({ file: path.relative(repoDir, m.path), dep: depName, from: spec, to: nextSpec });
          }
        }
      }
    }
  }

  // Sync overrides in root package.json
  const rootManifest = manifests.find((m) => m.isRoot);
  let overridesSynced = 0;
  if (rootManifest && rootManifest.data.overrides) {
    overridesSynced = syncOverridesObj(rootManifest.data.overrides, updatedVersions);
  }

  // Bump patch version on public packages if any dependency/override changed
  const bumpedPackages = {};
  if (bumpPatchPublic && (changes.length > 0 || overridesSynced > 0)) {
    for (const m of manifests) {
      const pkg = m.data;
      const isPublic = pkg.publishConfig?.access === 'public' || (pkg.private !== true && Boolean(pkg.publishConfig));
      if (isPublic && pkg.name && pkg.version) {
        const cur = parseSemver(pkg.version);
        if (cur) {
          const nextVer = `${cur.major}.${cur.minor}.${cur.patch + 1}`;
          pkg.version = nextVer;
          bumpedPackages[pkg.name] = nextVer;
        }
      }
    }

    // Sync sibling intra-monorepo refs to bumped public packages
    if (Object.keys(bumpedPackages).length > 0) {
      for (const m of manifests) {
        for (const sec of ['dependencies', 'devDependencies']) {
          const deps = m.data[sec];
          if (!deps) continue;
          for (const [pubName, nextVer] of Object.entries(bumpedPackages)) {
            if (deps[pubName] && !/^(\*|workspace:)/.test(deps[pubName])) {
              deps[pubName] = `^${nextVer}`;
            }
          }
        }
      }
    }
  }

  const modifiedFiles = [];
  for (const m of manifests) {
    if (writeJsonPreservingIndent(m.path, m.data)) {
      modifiedFiles.push(path.relative(repoDir, m.path));
    }
  }

  console.log(JSON.stringify({
    modifiedFiles,
    dependencyChanges: changes,
    overridesSynced,
    bumpedPackages,
  }, null, 2));
}

function cmdWriteEscalation(args) {
  const repoDir = path.resolve(args[0] || '.');
  let step = 'unknown';
  let logFile = null;
  let auditFile = null;
  let outdatedFile = null;

  for (let i = 1; i < args.length; i++) {
    if (args[i] === '--step') step = args[++i];
    else if (args[i] === '--log-file') logFile = args[++i];
    else if (args[i] === '--audit-json') auditFile = args[++i];
    else if (args[i] === '--outdated-json') outdatedFile = args[++i];
  }

  const auditSummary = { metadata: null, advisories: [] };
  if (auditFile && fs.existsSync(auditFile)) {
    try {
      const auditData = JSON.parse(fs.readFileSync(auditFile, 'utf8') || '{}');
      auditSummary.metadata = auditData.metadata?.vulnerabilities || null;
      if (auditData.vulnerabilities && typeof auditData.vulnerabilities === 'object') {
        for (const [pkg, info] of Object.entries(auditData.vulnerabilities)) {
          auditSummary.advisories.push({
            package: pkg,
            severity: info.severity,
            range: info.range,
            fixAvailable: info.fixAvailable,
          });
        }
      }
    } catch {
      // Ignore malformed audit JSON
    }
  }

  const outdatedMajors = [];
  if (outdatedFile && fs.existsSync(outdatedFile)) {
    try {
      const outdatedData = flattenOutdated(JSON.parse(fs.readFileSync(outdatedFile, 'utf8') || '{}'));
      for (const [pkg, items] of outdatedData.entries()) {
        for (const item of items) {
          const cur = parseSemver(item.current);
          const lat = parseSemver(item.latest);
          if (cur && lat && lat.major > cur.major) {
            outdatedMajors.push({ package: pkg, current: item.current, latest: item.latest });
            break;
          }
        }
      }
    } catch {
      // Ignore malformed outdated JSON
    }
  }

  let logTail = '';
  if (logFile && fs.existsSync(logFile)) {
    const lines = fs.readFileSync(logFile, 'utf8').split(/\r?\n/);
    logTail = lines.slice(-80).join('\n').trim();
  }

  const escalation = {
    repo: path.basename(repoDir),
    timestamp: new Date().toISOString(),
    failedStep: step,
    auditSummary,
    outdatedMajors,
    logTail,
    recoveryGuidance: [
      'Inspect failedStep and auditSummary/logTail.',
      'If a cross-major upgrade or code/type fix is needed, apply surgical fix and run verify-gates.sh --strict-audit.',
      'If source or test files were edited, open PR for human review instead of unattended auto-merge.',
    ],
  };

  const gitDir = path.join(repoDir, '.git');
  const outPath = fs.existsSync(gitDir)
    ? path.join(gitDir, 'deps-escalation.json')
    : path.join(repoDir, 'deps-escalation.json');
  fs.writeFileSync(outPath, JSON.stringify(escalation, null, 2) + '\n', 'utf8');
  console.log(outPath);
}

const [, , subcommand, ...rest] = process.argv;
switch (subcommand) {
  case 'plan-waves':
    cmdPlanWaves(rest);
    break;
  case 'bump-manifests':
    cmdBumpManifests(rest);
    break;
  case 'write-escalation':
    cmdWriteEscalation(rest);
    break;
  default:
    console.error('Usage: deps-graph.mjs <plan-waves|bump-manifests|write-escalation> ...');
    process.exit(1);
}
