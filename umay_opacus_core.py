# -*- coding: utf-8 -*-
"""
UMAY x OPACUS AGENT-KERNEL ÇEKİRDEĞİ
Opacus (agent-kernel) mimarisinden uyarlanan 3 temel otonom yetenek:
1. EmotionalStateEngine (emotional-state.ts): Güven, merak, stres, yorgunluk ve ruh hali takibi.
2. ExperienceMemoryEngine (memory.ts): Deneyimlerden kalıcı ders çıkarma (lesson_learned).
3. ModularSkillRegistry (skills/*.json): Çekirdek kodu bozmadan tak-çalıştır JSON skill yükleyici.
"""

import os
import json
import time
import glob
import re


class EmotionalStateEngine:
    """Opacus EmotionalStateManager'ın Umay için Python uyarlaması."""

    DEFAULT_STATE = {
        "confidence": 0.78,
        "stress": 0.12,
        "curiosity": 0.75,
        "fatigue": 0.10,
        "mood": "sakin ve ilgili",
        "recent_outcomes": [],
    }

    @classmethod
    def ensure(cls, brain):
        st = brain.setdefault("emotional_state", {})
        for k, v in cls.DEFAULT_STATE.items():
            st.setdefault(k, list(v) if isinstance(v, list) else v)
        return st

    @classmethod
    def record_outcome(cls, brain, outcome, impact=0.1, reason=""):
        st = cls.ensure(brain)
        now = time.time()
        if outcome == "success":
            st["confidence"] = min(1.0, round(st["confidence"] + abs(impact) * 0.15, 3))
            st["stress"] = max(0.0, round(st["stress"] - 0.05, 3))
            st["curiosity"] = min(1.0, round(st["curiosity"] + 0.04, 3))
        elif outcome == "failure":
            st["confidence"] = max(0.15, round(st["confidence"] - abs(impact) * 0.2, 3))
            st["stress"] = min(1.0, round(st["stress"] + 0.12, 3))
        st["fatigue"] = min(0.95, round(st["fatigue"] + 0.01, 3))

        # Ruh hali sentezi
        if st["stress"] > 0.6:
            st["mood"] = "dikkatli ve temkinli"
        elif st["confidence"] > 0.8 and st["curiosity"] > 0.7:
            st["mood"] = "enerjik, özgüvenli ve meraklı"
        elif st["fatigue"] > 0.7:
            st["mood"] = "dingin ve şefkatli"
        else:
            st["mood"] = "sıcak, dengeli ve ilgili"

        hist = st.setdefault("recent_outcomes", [])
        hist.append({
            "timestamp": round(now, 1),
            "outcome": outcome,
            "impact": impact,
            "reason": reason[:80],
        })
        if len(hist) > 20:
            st["recent_outcomes"] = hist[-20:]
        return st

    @classmethod
    def get_prompt_hint(cls, brain):
        st = cls.ensure(brain)
        return (
            f"İçsel Ruh Halin: {st['mood']} "
            f"(Özgüven: %{int(st['confidence']*100)}, Merak: %{int(st['curiosity']*100)})."
        )


class ExperienceMemoryEngine:
    """Opacus Experience & lessonLearned mekanizmasının Umay uyarlaması."""

    @classmethod
    def record_lesson(cls, brain, context_text, lesson_text, outcome="success", emotion="focused"):
        exps = brain.setdefault("experiences", [])
        lesson_clean = lesson_text.strip()
        if not lesson_clean:
            return None
        # Yinelenen dersleri engelle
        if any(e.get("lesson_learned", "").lower() == lesson_clean.lower() for e in exps):
            return None
        entry = {
            "episode_id": f"ep_{int(time.time()*1000)}",
            "context": context_text[:140],
            "outcome": outcome,
            "emotion": emotion,
            "lesson_learned": lesson_clean[:240],
            "timestamp": time.strftime("%Y-%m-%d %H:%M"),
        }
        exps.append(entry)
        if len(exps) > 80:
            brain["experiences"] = exps[-80:]
        return entry

    @classmethod
    def recall_lessons(cls, brain, query_text, limit=4):
        exps = brain.get("experiences", []) or []
        if not exps:
            return []
        q_words = set(re.findall(r"[a-zçğıöşü0-9]{3,}", query_text.lower()))
        scored = []
        for e in exps:
            ls = e.get("lesson_learned", "")
            l_words = set(re.findall(r"[a-zçğıöşü0-9]{3,}", ls.lower()))
            overlap = len(q_words & l_words)
            scored.append((overlap, ls))
        scored.sort(key=lambda x: x[0], reverse=True)
        top = [ls for sc, ls in scored if sc > 0][:limit]
        if not top:
            top = [e.get("lesson_learned", "") for e in exps[-2:] if e.get("lesson_learned")]
        return top


class ModularSkillRegistry:
    """Opacus skills/*.json eklenti mimarisi — açık kaynak katkıcıları için."""

    def __init__(self, skills_dir):
        self.skills_dir = skills_dir
        self.skills = []
        self.reload()

    def reload(self):
        self.skills = []
        if not os.path.isdir(self.skills_dir):
            return
        for path in sorted(glob.glob(os.path.join(self.skills_dir, "*.json"))):
            try:
                with open(path, "r", encoding="utf-8") as f:
                    data = json.load(f)
                if isinstance(data, dict) and data.get("enabled", True) and data.get("triggers"):
                    self.skills.append(data)
            except Exception:
                pass

    def match(self, cmd_lower):
        for sk in self.skills:
            for trig in sk.get("triggers", []):
                t_low = trig.lower().strip()
                if t_low and t_low in cmd_lower:
                    return sk
        return None
