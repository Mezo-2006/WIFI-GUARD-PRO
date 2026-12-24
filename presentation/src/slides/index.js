import { makeTour } from './tour.js';
import title from './s01-title.js';
import question from './s02-question.js';
import spec from './s03-spec.js';
import team from './s04-team.js';
import arch from './s05-architecture.js';
import doctor from './s06-doctor.js';
import score from './s07-score.js';
import usage from './s09-usage.js';
import face from './s10-interface.js';
import rep from './s12-reporting.js';
import cons from './s13-constellation.js';
import agent from './s15-agent.js';
import finale from './s14-finale.js';

export const SLIDES = [title, question, spec, team, arch,
  makeTour('conn'), doctor, score, makeTour('net'), makeTour('usage'), usage,
  makeTour('reports'), rep, agent, makeTour('ai'), makeTour('labs'), face, cons, finale];
