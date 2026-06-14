# Report Review Checklist

Use this before handing any chapter to the supervisor or teammate for review.
A section is **review-ready** only when every item in its block is checked.

---

## Chapter 5.1 – Docker / Containerisation

### Prose
- [ ] Written in third person, past or present tense (no "we did X" → "X was implemented")
- [ ] Every design decision is justified (not just stated)
- [ ] No bullet-point lists where prose is expected
- [ ] No copy-paste from official Docker documentation
- [ ] All code listings have a listing number and caption
- [ ] All figures have a figure number and caption below the image
- [ ] Cross-references to appendix files are correct (`dockerfiles/…/Dockerfile`)

### Content coverage
- [ ] Multi-stage build rationale explained
- [ ] Base image selection justified for each image (Table 5.1)
- [ ] Non-root user explained for each image type
- [ ] `.dockerignore` purpose mentioned
- [ ] `HEALTHCHECK` purpose explained
- [ ] Image tagging convention defined

### Evidence (replace all `[INSERT …]` tags)
- [ ] Figure 5.1 — multi-stage build diagram
- [ ] Figure 5.2 — build terminal output (layer cache visible on 2nd build)
- [ ] Figure 5.3 — `docker images` listing with sizes
- [ ] Figure 5.4 — Moodle login page screenshot
- [ ] Figure 5.5 — all 5 images with tags and sizes

---

## Chapter 5.2 – Kubernetes Cluster Setup

### Prose
- [ ] Written in third person
- [ ] Minikube choice justified vs kubeadm
- [ ] Each addon's purpose explained
- [ ] Provisioning script referenced correctly (`scripts/cluster-setup.sh`)
- [ ] Validation script output described and referenced

### Evidence
- [ ] Figure 5.6 — `kubectl get nodes -o wide` showing 3 nodes Ready
- [ ] Figure 5.7 — `cluster-setup.sh` terminal output
- [ ] Figure 5.8 — `cluster-validate.sh` output (all 14 ✔)

---

## General (all sections)

- [ ] Page count is within the expected range (5.1 ≈ 3–4 pages, 5.2 ≈ 2 pages)
- [ ] References are cited where external sources are used
- [ ] Figures and listings are numbered sequentially within the chapter
- [ ] No TODO comments or placeholder text remains in the submitted version
- [ ] Spell-checked and grammar-checked
- [ ] Reviewed by at least one other team member before supervisor submission
