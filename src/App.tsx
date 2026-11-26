import { useCallback, useEffect, useMemo, useState } from "react";
import type { FormEvent } from "react";
import type { Session, User } from "@supabase/supabase-js";
import {
  ArrowDownRight,
  ArrowRight,
  ArrowUpRight,
  BadgeCheck,
  Bell,
  BookOpen,
  Check,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  CircleHelp,
  Clock3,
  Code2,
  Compass,
  GraduationCap,
  LayoutDashboard,
  LockKeyhole,
  LogOut,
  Mail,
  Menu,
  Play,
  Search,
  ShieldCheck,
  Sparkles,
  Star,
  Target,

  X,
} from "lucide-react";
import { isSupabaseConfigured, supabase } from "./lib/supabase";

type Course = {
  id: string;
  code: string;
  title: string;
  slug: string;
  subtitle: string | null;
  short_description: string | null;
  description: string | null;
  category: string | null;
  level: string;
  duration_hours: number | null;
  duration_weeks: number | null;
  is_free: boolean;
  list_price: number;
  sale_price: number | null;
  currency: string;
  rating_avg: number;
  rating_count: number;
  enrollment_count: number;
  is_featured: boolean;
  modules_count: number;
  lessons_count: number;
  thumbnail: string | null;
};

type Lesson = {
  id: string;
  title: string;
  lesson_type: string;
  content_md: string | null;
  external_url: string | null;
  duration_minutes: number | null;
  is_preview: boolean;
  is_mandatory: boolean;
  progress_pct: number;
  status: string;
};

type CourseModule = {
  id: string;
  title: string;
  description: string | null;
  lessons: Lesson[];
};

type CourseDetail = Course & {
  learning_outcomes: string[];
  requirements: string[];
  is_enrolled: boolean;
  enrollment_status: string | null;
  progress_pct: number;
  modules: CourseModule[];
};

type LearningItem = {
  enrollment_id: string;
  course_id: string;
  title: string;
  subtitle: string | null;
  category: string | null;
  level: string;
  progress_pct: number;
  enrollment_status: string;
  lessons_count: number;
  completed_lessons: number;
  duration_hours: number | null;
  thumbnail: string | null;
};

type AuthMode = "login" | "signup";
type DashboardTab = "discover" | "learning";

const courseArtwork = [
  "https://images.unsplash.com/photo-1677442136019-21780ecad995?auto=format&fit=crop&w=900&q=85",
  "https://images.unsplash.com/photo-1516321318423-f06f85e504b3?auto=format&fit=crop&w=900&q=85",
  "https://images.unsplash.com/photo-1555949963-ff9fe0c870eb?auto=format&fit=crop&w=900&q=85",
  "https://images.unsplash.com/photo-1516321497487-e288fb19713f?auto=format&fit=crop&w=900&q=85",
];

const formatPrice = (course: Pick<Course, "is_free" | "list_price" | "sale_price" | "currency">) => {
  if (course.is_free || (course.sale_price ?? course.list_price) === 0) return "Free";
  return new Intl.NumberFormat("en-IN", {
    style: "currency",
    currency: course.currency || "INR",
    maximumFractionDigits: 0,
  }).format(course.sale_price ?? course.list_price);
};

const getErrorMessage = (error: unknown) =>
  error instanceof Error ? error.message : "Something went wrong. Please try again.";

function App() {
  const [user, setUser] = useState<User | null>(null);
  const [authLoading, setAuthLoading] = useState(true);
  const [authMode, setAuthMode] = useState<AuthMode>("login");
  const [tab, setTab] = useState<DashboardTab>("discover");
  const [courses, setCourses] = useState<Course[]>([]);
  const [learning, setLearning] = useState<LearningItem[]>([]);
  const [dataLoading, setDataLoading] = useState(false);
  const [dashboardError, setDashboardError] = useState("");
  const [search, setSearch] = useState("");
  const [category, setCategory] = useState("All courses");
  const [selectedCourse, setSelectedCourse] = useState<CourseDetail | null>(null);
  const [selectedLesson, setSelectedLesson] = useState<Lesson | null>(null);
  const [courseLoading, setCourseLoading] = useState(false);
  const [busyAction, setBusyAction] = useState("");
  const [authMessage, setAuthMessage] = useState("");
  const [authError, setAuthError] = useState("");
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [termsAccepted, setTermsAccepted] = useState(false);

  useEffect(() => {
    if (!supabase) {
      setAuthLoading(false);
      return;
    }

    void supabase.auth.getSession().then(({ data, error }) => {
      if (error) setAuthError(error.message);
      setUser(data.session?.user ?? null);
      setAuthLoading(false);
    });

    const {
      data: { subscription },
    } = supabase.auth.onAuthStateChange((_event, session: Session | null) => {
      setUser(session?.user ?? null);
      setAuthLoading(false);
      setAuthError("");
      setAuthMessage("");
    });

    return () => subscription.unsubscribe();
  }, []);

  const loadDashboard = useCallback(async () => {
    if (!supabase || !user) return;
    setDataLoading(true);
    setDashboardError("");
    try {
      const [catalogResult, learningResult] = await Promise.all([
        supabase.rpc("get_course_catalog"),
        supabase.rpc("get_my_learning"),
      ]);
      if (catalogResult.error) throw catalogResult.error;
      if (learningResult.error) throw learningResult.error;
      setCourses((catalogResult.data ?? []) as Course[]);
      setLearning((learningResult.data ?? []) as LearningItem[]);
    } catch (error) {
      setDashboardError(
        `${getErrorMessage(error)} Make sure the LMS setup SQL has been run and the lms schema is exposed in Supabase API settings.`,
      );
    } finally {
      setDataLoading(false);
    }
  }, [user]);

  useEffect(() => {
    if (user) void loadDashboard();
  }, [user, loadDashboard]);

  useEffect(() => {
    if (!selectedCourse) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        setSelectedCourse(null);
        setSelectedLesson(null);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [selectedCourse]);

  const categories = useMemo(
    () => ["All courses", ...new Set(courses.map((course) => course.category).filter((value): value is string => Boolean(value)))],
    [courses],
  );

  const visibleCourses = useMemo(() => {
    const query = search.trim().toLowerCase();
    return courses.filter((course) => {
      const matchesCategory = category === "All courses" || course.category === category;
      const matchesQuery =
        !query ||
        [course.title, course.subtitle, course.short_description, course.category, course.level]
          .some((value) => value?.toLowerCase().includes(query));
      return matchesCategory && matchesQuery;
    });
  }, [category, courses, search]);

  const openCourse = async (courseId: string) => {
    if (!supabase) return;
    setSelectedCourse(null);
    setSelectedLesson(null);
    setCourseLoading(true);
    try {
      const { data, error } = await supabase.rpc("get_course_detail", {
        p_course_id: courseId,
      });
      if (error) throw error;
      if (!data) throw new Error("This course is no longer available.");
      const detail = data as CourseDetail;
      setSelectedCourse(detail);
      const firstLesson = detail.modules.flatMap((module) => module.lessons).find(
        (lesson) => detail.is_enrolled || lesson.is_preview,
      );
      setSelectedLesson(firstLesson ?? null);
    } catch (error) {
      setDashboardError(getErrorMessage(error));
    } finally {
      setCourseLoading(false);
    }
  };

  const handleAuth = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!supabase) return;
    setAuthError("");
    setAuthMessage("");
    setBusyAction("auth");
    const formData = new FormData(event.currentTarget);
    const email = String(formData.get("email") ?? "").trim();
    const password = String(formData.get("password") ?? "");

    try {
      if (authMode === "signup") {
        if (!termsAccepted) throw new Error("Please accept the terms to create your account.");
        const firstName = String(formData.get("firstName") ?? "").trim();
        const lastName = String(formData.get("lastName") ?? "").trim();
        if (firstName.length < 2) throw new Error("Enter your first name.");
        if (password.length < 8) throw new Error("Use a password with at least 8 characters.");
        const { data, error } = await supabase.auth.signUp({
          email,
          password,
          options: {
            data: {
              first_name: firstName,
              last_name: lastName,
              terms_accepted_at: new Date().toISOString(),
            },
          },
        });
        if (error) throw error;
        if (!data.session) {
          setAuthMessage("Your account is ready. Check your inbox to confirm your email and sign in.");
        }
      } else {
        const { error } = await supabase.auth.signInWithPassword({ email, password });
        if (error) throw error;
      }
    } catch (error) {
      setAuthError(getErrorMessage(error));
    } finally {
      setBusyAction("");
    }
  };

  const resetPassword = async () => {
    if (!supabase) return;
    const email = window.prompt("Enter the email address on your account:");
    if (!email?.trim()) return;
    setAuthError("");
    setAuthMessage("");
    setBusyAction("reset");
    try {
      const { error } = await supabase.auth.resetPasswordForEmail(email.trim(), {
        redirectTo: window.location.origin,
      });
      if (error) throw error;
      setAuthMessage("If an account exists for that email, a password reset link is on its way.");
    } catch (error) {
      setAuthError(getErrorMessage(error));
    } finally {
      setBusyAction("");
    }
  };

  const enroll = async () => {
    if (!supabase || !selectedCourse) return;
    setBusyAction("enroll");
    setDashboardError("");
    try {
      const { error } = await supabase.rpc("enroll_in_free_course", {
        p_course_id: selectedCourse.id,
      });
      if (error) throw error;
      await loadDashboard();
      await openCourse(selectedCourse.id);
    } catch (error) {
      setDashboardError(getErrorMessage(error));
    } finally {
      setBusyAction("");
    }
  };

  const markLessonComplete = async () => {
    if (!supabase || !selectedCourse || !selectedLesson) return;
    setBusyAction("lesson");
    try {
      const { error } = await supabase.rpc("update_lesson_progress", {
        p_course_id: selectedCourse.id,
        p_lesson_id: selectedLesson.id,
        p_progress_pct: 100,
        p_last_position_seconds: (selectedLesson.duration_minutes ?? 0) * 60,
      });
      if (error) throw error;
      await loadDashboard();
      await openCourse(selectedCourse.id);
    } catch (error) {
      setDashboardError(getErrorMessage(error));
    } finally {
      setBusyAction("");
    }
  };

  const signOut = async () => {
    if (!supabase) return;
    const { error } = await supabase.auth.signOut();
    if (error) setDashboardError(error.message);
    setSelectedCourse(null);
    setSelectedLesson(null);
    setCourses([]);
    setLearning([]);
    setTab("discover");
  };

  if (!isSupabaseConfigured) return <SetupScreen />;
  if (authLoading) {
    return (
      <div className="loading-screen">
        <div className="brand-mark brand-mark-dark"><GraduationCap size={20} strokeWidth={2.2} /></div>
        <span className="loading-pulse">Getting your learning space ready</span>
      </div>
    );
  }

  if (!user) {
    return (
      <AuthScreen
        mode={authMode}
        setMode={(mode) => {
          setAuthMode(mode);
          setAuthError("");
          setAuthMessage("");
        }}
        onSubmit={handleAuth}
        onResetPassword={resetPassword}
        loading={busyAction === "auth"}
        resetting={busyAction === "reset"}
        error={authError}
        message={authMessage}
        termsAccepted={termsAccepted}
        setTermsAccepted={setTermsAccepted}
      />
    );
  }

  const displayName =
    user.user_metadata?.first_name ||
    user.user_metadata?.full_name?.split(" ")[0] ||
    user.email?.split("@")[0] ||
    "Learner";
  const initials = displayName.slice(0, 1).toUpperCase();
  const completedCourses = learning.filter((item) => item.enrollment_status === "completed").length;
  const averageProgress =
    learning.length > 0
      ? Math.round(learning.reduce((sum, item) => sum + Number(item.progress_pct), 0) / learning.length)
      : 0;
  const continueLearning = [...learning].sort((a, b) => b.progress_pct - a.progress_pct)[0];

  return (
    <div className="app-shell">
      {mobileMenuOpen && <button className="mobile-backdrop" onClick={() => setMobileMenuOpen(false)} aria-label="Close menu" />}
      <aside className={`sidebar ${mobileMenuOpen ? "sidebar-open" : ""}`}>
        <a className="brand-lockup" href="#" onClick={(event) => event.preventDefault()}>
          <span className="brand-mark"><GraduationCap size={20} strokeWidth={2.2} /></span>
          <span className="brand-word">nithub<span className="brand-dot">.</span></span>
        </a>
        <div className="workspace-label">LEARNING SPACE</div>
        <nav className="main-nav" aria-label="Main navigation">
          <button
            className={`nav-item ${tab === "discover" ? "nav-item-active" : ""}`}
            onClick={() => { setTab("discover"); setMobileMenuOpen(false); }}
          >
            <LayoutDashboard size={18} /><span>Discover</span>
          </button>
          <button
            className={`nav-item ${tab === "learning" ? "nav-item-active" : ""}`}
            onClick={() => { setTab("learning"); setMobileMenuOpen(false); }}
          >
            <BookOpen size={18} /><span>My learning</span>
            {learning.length > 0 && <span className="nav-count">{learning.length}</span>}
          </button>
        </nav>
        <div className="sidebar-bottom">
          <div className="help-card">
            <span className="help-icon"><CircleHelp size={17} /></span>
            <strong>Need a hand?</strong>
            <span>We’re here to help you keep moving.</span>
            <a href="mailto:hello@nithub.in">Get support <ArrowUpRight size={13} /></a>
          </div>
          <button className="profile-button" onClick={() => void signOut()}>
            <span className="avatar">{initials}</span>
            <span className="profile-name"><strong>{displayName}</strong><small>Student account</small></span>
            <LogOut className="profile-logout" size={16} />
          </button>
        </div>
      </aside>

      <main className="main-panel">
        <header className="topbar">
          <button className="icon-button mobile-menu-button" onClick={() => setMobileMenuOpen(true)} aria-label="Open menu"><Menu size={20} /></button>
          <div className="breadcrumb"><span>Workspace</span><ChevronRight size={15} /><strong>{tab === "discover" ? "Discover" : "My learning"}</strong></div>
          <div className="topbar-actions">
            <div className="secure-label"><ShieldCheck size={15} /> Your progress is saved</div>
            <span className="topbar-divider" />
            <button className="icon-button notification-button" aria-label="Notifications"><Bell size={18} /><i /></button>
            <span className="avatar avatar-small">{initials}</span>
          </div>
        </header>

        <div className="page-content">
          {dashboardError && (
            <div className="inline-alert" role="alert">
              <span>{dashboardError}</span>
              <button onClick={() => setDashboardError("")} aria-label="Dismiss error"><X size={15} /></button>
            </div>
          )}
          {tab === "discover" ? (
            <>
              <section className="welcome-row">
                <div>
                  <div className="eyebrow"><span className="eyebrow-line" /> YOUR NEXT CHAPTER STARTS HERE</div>
                  <h1>Good morning, {displayName}<span className="greeting-dot">.</span></h1>
                  <p className="welcome-subtitle">A little progress each day adds up to big results.</p>
                </div>
                <button className="secondary-button journey-button" onClick={() => setTab("learning")}>
                  My learning <ArrowRight size={16} />
                </button>
              </section>

              <section className="hero-card">
                <div className="hero-copy">
                  <div className="hero-kicker"><Sparkles size={14} /> THE FUTURE IS YOURS TO BUILD</div>
                  <h2>Make your next<br />big thing <em>happen.</em></h2>
                  <p>Practical skills. Expert mentors. A future that looks like you imagined.</p>
                  <button className="hero-button" onClick={() => document.getElementById("course-library")?.scrollIntoView({ behavior: "smooth" })}>
                    Explore learning paths <ArrowRight size={16} />
                  </button>
                </div>
                <div className="hero-art" aria-label="Abstract three-dimensional learning illustration">
                  <div className="art-orbit orbit-one" /><div className="art-orbit orbit-two" />
                  <div className="art-core"><div className="art-core-inner"><Sparkles size={35} /></div></div>
                  <div className="art-float float-python"><Code2 size={17} /><span>AI &amp; code</span></div>
                  <div className="art-float float-idea"><Target size={17} /><span>Big ideas</span></div>
                  <div className="art-float float-star"><Star size={15} fill="currentColor" /></div>
                  <span className="art-caption">DESIGNED FOR WHAT’S NEXT</span>
                </div>
                <div className="hero-index">01 <span>/</span> 03</div>
              </section>

              <section className="stats-row" aria-label="Your learning at a glance">
                <StatCard icon={<BookOpen size={18} />} label="Courses in progress" value={String(learning.length).padStart(2, "0")} note={learning.length === 1 ? "One step at a time" : "Your personal library"} tone="green" />
                <StatCard icon={<Target size={18} />} label="Average progress" value={`${averageProgress}%`} note={averageProgress > 0 ? "Keep the momentum" : "Your journey starts here"} tone="blue" />
                <StatCard icon={<BadgeCheck size={18} />} label="Completed courses" value={String(completedCourses).padStart(2, "0")} note="Every finish is a new beginning" tone="orange" />
                <div className="streak-card">
                  <div className="streak-icon"><Sparkles size={18} /></div>
                  <div><strong>Small steps, big things.</strong><span>Show up for your future today.</span></div>
                  <ArrowUpRight size={15} className="streak-arrow" />
                </div>
              </section>

              {continueLearning && (
                <section className="continue-card">
                  <div className="continue-art" style={{ backgroundImage: `linear-gradient(0deg,rgba(8,19,23,.44),transparent),url("${artFor(continueLearning.course_id, courses)}")` }}>
                    <span><Play size={13} fill="currentColor" /> PICK UP WHERE YOU LEFT OFF</span>
                  </div>
                  <div className="continue-details">
                    <div className="continue-copy"><span className="section-kicker">YOUR LEARNING PATH</span><h3>{continueLearning.title}</h3><span>{continueLearning.category || "Professional learning"} · {continueLearning.level}</span></div>
                    <div className="continue-progress"><div className="progress-caption"><span>{continueLearning.progress_pct}% complete</span><span>{continueLearning.completed_lessons}/{continueLearning.lessons_count} lessons</span></div><div className="progress-track"><span style={{ width: `${continueLearning.progress_pct}%` }} /></div></div>
                    <button className="continue-button" onClick={() => void openCourse(continueLearning.course_id)}>Continue <ArrowRight size={15} /></button>
                  </div>
                </section>
              )}

              <section className="catalog-section" id="course-library">
                <div className="section-heading">
                  <div><div className="section-kicker">FIND YOUR NEXT SKILL</div><h2>Made for your <em>next move.</em></h2></div>
                  <div className="catalog-count">{courses.length} thoughtfully designed courses <ArrowDownRight size={15} /></div>
                </div>
                <div className="catalog-toolbar">
                  <div className="category-pills">
                    {categories.map((item) => (
                      <button key={item} className={`category-pill ${category === item ? "category-pill-active" : ""}`} onClick={() => setCategory(item)}>{item}</button>
                    ))}
                  </div>
                  <label className="search-field">
                    <Search size={16} /><input type="search" placeholder="Find your next skill..." value={search} onChange={(event) => setSearch(event.target.value)} />
                    <kbd>/</kbd>
                  </label>
                </div>
                {dataLoading ? (
                  <div className="catalog-loading"><span className="loading-pulse">Finding your next great course</span></div>
                ) : visibleCourses.length === 0 ? (
                  <div className="empty-courses">
                    <span className="empty-icon"><Compass size={23} /></span>
                    <h3>{courses.length === 0 ? "Your next skill is just around the corner." : "No courses found."}</h3>
                    <p>{courses.length === 0 ? "Our learning paths are getting ready. Check back soon, or contact the team to find your fit." : "Try another search or choose a different category."}</p>
                    {courses.length === 0 && <a href="mailto:hello@nithub.in">Talk to a learning advisor <ArrowUpRight size={14} /></a>}
                  </div>
                ) : (
                  <div className="course-grid">
                    {visibleCourses.map((course, index) => (
                      <CourseCard key={course.id} course={course} index={index} onClick={() => void openCourse(course.id)} />
                    ))}
                  </div>
                )}
              </section>
            </>
          ) : (
            <section className="learning-page">
              <div className="eyebrow"><span className="eyebrow-line" /> YOUR PERSONAL LIBRARY</div>
              <div className="learning-heading"><div><h1>Your learning<span className="greeting-dot">.</span></h1><p>Every lesson is a step closer to what’s next.</p></div><span className="library-count">{learning.length} {learning.length === 1 ? "course" : "courses"}</span></div>
              {dataLoading ? <div className="catalog-loading"><span className="loading-pulse">Loading your learning</span></div> :
                learning.length === 0 ? (
                  <div className="empty-courses learning-empty"><span className="empty-icon"><BookOpen size={23} /></span><h3>Your learning journey starts here.</h3><p>Explore the course library and enroll in a free course to add your first learning path.</p><button className="primary-button" onClick={() => setTab("discover")}>Discover courses <ArrowRight size={15} /></button></div>
                ) : (
                  <div className="learning-grid">
                    {learning.map((item, index) => <LearningCard key={item.enrollment_id} item={item} image={artFor(item.course_id, courses, index)} onClick={() => void openCourse(item.course_id)} />)}
                  </div>
                )}
            </section>
          )}
          <footer className="page-footer"><span>© 2025 Nithub Learning</span><span>Curiosity looks good on you. <Sparkles size={13} /></span></footer>
        </div>
      </main>
      {courseLoading && <div className="modal-loading"><span className="loading-pulse">Opening your course</span></div>}
      {selectedCourse && (
        <CourseModal
          course={selectedCourse}
          selectedLesson={selectedLesson}
          setSelectedLesson={setSelectedLesson}
          onClose={() => { setSelectedCourse(null); setSelectedLesson(null); }}
          onEnroll={enroll}
          onComplete={markLessonComplete}
          action={busyAction}
          error={dashboardError}
          onDismissError={() => setDashboardError("")}
        />
      )}
    </div>
  );
}

function SetupScreen() {
  return (
    <div className="setup-screen">
      <div className="setup-card">
        <span className="brand-mark"><GraduationCap size={20} /></span>
        <div className="eyebrow"><span className="eyebrow-line" /> A QUICK FIRST STEP</div>
        <h1>Your learning space<br />is almost <em>ready.</em></h1>
        <p>Connect your Supabase project to turn on secure sign-in, your course library and saved learning progress.</p>
        <ol className="setup-steps">
          <li><span>01</span><div><strong>Add your project credentials</strong><small>Copy <code>.env.example</code> to <code>.env.local</code>, then add your Supabase URL and publishable key.</small></div></li>
          <li><span>02</span><div><strong>Set up the LMS database</strong><small>Run <code>nithub_lms_schema.sql</code>, followed by <code>supabase_lms_setup.sql</code>.</small></div></li>
          <li><span>03</span><div><strong>Expose the LMS API</strong><small>Add <code>lms</code> to Supabase → Project Settings → API → Exposed schemas, then restart the app.</small></div></li>
        </ol>
        <div className="setup-note"><LockKeyhole size={15} /><span>Never put a Supabase service-role key in the browser app. Use the anon/publishable key.</span></div>
      </div>
      <div className="setup-art"><div className="setup-orb"><Sparkles size={42} /></div><div className="setup-orbit setup-orbit-one" /><div className="setup-orbit setup-orbit-two" /><span>BUILT FOR WHAT’S NEXT</span></div>
    </div>
  );
}

type AuthScreenProps = {
  mode: AuthMode;
  setMode: (mode: AuthMode) => void;
  onSubmit: (event: FormEvent<HTMLFormElement>) => void;
  onResetPassword: () => void;
  loading: boolean;
  resetting: boolean;
  error: string;
  message: string;
  termsAccepted: boolean;
  setTermsAccepted: (value: boolean) => void;
};

function AuthScreen({ mode, setMode, onSubmit, onResetPassword, loading, resetting, error, message, termsAccepted, setTermsAccepted }: AuthScreenProps) {
  return (
    <div className="auth-page">
      <section className="auth-visual">
        <a className="brand-lockup auth-brand" href="#" onClick={(event) => event.preventDefault()}><span className="brand-mark brand-mark-light"><GraduationCap size={20} /></span><span className="brand-word">nithub<span className="brand-dot">.</span></span></a>
        <div className="visual-copy"><div className="hero-kicker"><Sparkles size={14} /> A DIFFERENT KIND OF LEARNING</div><h1>Curiosity looks<br />good <em>on you.</em></h1><p>Build skills that open doors. One thoughtful lesson, one brave next step at a time.</p><div className="visual-tags"><span><Check size={13} /> Learn by doing</span><span><Check size={13} /> Grow at your pace</span></div></div>
        <div className="visual-art" aria-label="Three-dimensional illustration representing creativity and learning">
          <div className="visual-grid" /><div className="visual-ring visual-ring-a" /><div className="visual-ring visual-ring-b" /><div className="visual-sphere"><div className="sphere-shine" /><div className="sphere-cut" /></div>
          <div className="visual-badge badge-one"><Code2 size={17} /><span>BUILD SOMETHING<br /><b>REAL</b></span></div>
          <div className="visual-badge badge-two"><Sparkles size={17} /><span>YOUR NEXT<br /><b>BIG IDEA</b></span></div>
          <span className="visual-orbit-dot" />
        </div>
        <div className="visual-footer"><span>LEARN WITH PURPOSE. MOVE WITH CONFIDENCE.</span><span>01 — 03</span></div>
      </section>

      <section className="auth-panel">
        <div className="auth-topline"><span>YOUR FUTURE, IN PROGRESS</span><span>Already a member? <button onClick={() => setMode(mode === "login" ? "signup" : "login")}>{mode === "login" ? "Create an account" : "Sign in"}</button></span></div>
        <div className="auth-content">
          <div className="auth-heading"><div className="eyebrow"><span className="eyebrow-line" /> {mode === "login" ? "WELCOME BACK" : "YOUR NEXT CHAPTER"}</div><h2>{mode === "login" ? <>Good to see<br />you <em>again.</em></> : <>Start something<br /><em>remarkable.</em></>}</h2><p>{mode === "login" ? "Pick up right where your curiosity left off." : "Create your account. Your next big thing starts here."}</p></div>
          {error && <div className="form-alert" role="alert">{error}</div>}
          {message && <div className="form-success" role="status"><CheckCircle2 size={17} />{message}</div>}
          <form className="auth-form" onSubmit={onSubmit}>
            {mode === "signup" && (
              <div className="name-row">
                <label className="form-field"><span>First name</span><input name="firstName" type="text" placeholder="Aarav" autoComplete="given-name" required minLength={2} /></label>
                <label className="form-field"><span>Last name <small>OPTIONAL</small></span><input name="lastName" type="text" placeholder="Sharma" autoComplete="family-name" /></label>
              </div>
            )}
            <label className="form-field"><span>Email address</span><span className="input-wrap"><Mail size={17} /><input name="email" type="email" placeholder="you@example.com" autoComplete="email" required /></span></label>
            <label className="form-field"><span>Password {mode === "signup" && <small>MINIMUM 8 CHARACTERS</small>}</span><span className="input-wrap"><LockKeyhole size={17} /><input name="password" type="password" placeholder={mode === "login" ? "Enter your password" : "Create a strong password"} autoComplete={mode === "login" ? "current-password" : "new-password"} required minLength={mode === "signup" ? 8 : undefined} /></span></label>
            {mode === "signup" ? (
              <label className="terms-field"><input type="checkbox" checked={termsAccepted} onChange={(event) => setTermsAccepted(event.target.checked)} /><span>I agree to the terms of service and privacy policy.</span></label>
            ) : <button className="forgot-link" type="button" onClick={onResetPassword} disabled={resetting}>{resetting ? "Sending reset link..." : "Forgot your password?"}</button>}
            <button className="auth-submit" type="submit" disabled={loading}>{loading ? <span className="button-spinner" /> : <>{mode === "login" ? "Sign in to your space" : "Create my account"} <ArrowRight size={17} /></>}</button>
          </form>
          <div className="auth-switch">{mode === "login" ? "New around here?" : "Already have an account?"} <button onClick={() => setMode(mode === "login" ? "signup" : "login")}>{mode === "login" ? "Create your account" : "Sign in instead"}</button></div>
          <div className="auth-assurance"><ShieldCheck size={15} /><span>Private by design. Your learning journey belongs to you.</span></div>
        </div>
        <div className="auth-copyright">© 2025 Nithub Learning <span>Made for what’s next <Sparkles size={13} /></span></div>
      </section>
    </div>
  );
}

function StatCard({ icon, label, value, note, tone }: { icon: React.ReactNode; label: string; value: string; note: string; tone: string }) {
  return <div className="stat-card"><span className={`stat-icon stat-${tone}`}>{icon}</span><div className="stat-text"><span>{label}</span><div className="stat-value">{value}</div><small>{note}</small></div><ArrowUpRight size={14} className="stat-arrow" /></div>;
}

function artFor(id: string, courses: Course[], index = 0) {
  const courseIndex = courses.findIndex((course) => course.id === id);
  return courses[courseIndex]?.thumbnail || courseArtwork[(courseIndex >= 0 ? courseIndex : index) % courseArtwork.length];
}

function CourseCard({ course, index, onClick }: { course: Course; index: number; onClick: () => void }) {
  return (
    <article className="course-card" onClick={onClick} onKeyDown={(event) => { if (event.key === "Enter" || event.key === " ") onClick(); }} role="button" tabIndex={0}>
      <div className="course-image" style={{ backgroundImage: `linear-gradient(0deg,rgba(9,20,24,.34),transparent 58%),url("${course.thumbnail || courseArtwork[index % courseArtwork.length]}")` }}>
        <span className="course-category">{course.category || course.level}</span>
        {course.is_featured && <span className="featured-label"><Sparkles size={11} /> HANDPICKED</span>}
        <button className="course-open" aria-label={`Open ${course.title}`} tabIndex={-1}><ArrowUpRight size={17} /></button>
      </div>
      <div className="course-card-body">
        <div className="course-meta"><span>{course.level.replaceAll("_", " ")}</span><span className="meta-dot" /><span>{course.duration_hours ? `${course.duration_hours} hours` : "Learn at your pace"}</span></div>
        <h3>{course.title}</h3>
        <p>{course.subtitle || course.short_description || "Build practical skills with this hands-on learning path."}</p>
        <div className="course-card-bottom"><div className="course-rating"><Star size={13} fill="currentColor" /><strong>{Number(course.rating_avg || 5).toFixed(1)}</strong><span>({course.rating_count || "new"})</span></div><span className={`course-price ${formatPrice(course) === "Free" ? "price-free" : ""}`}>{formatPrice(course)}</span></div>
      </div>
    </article>
  );
}

function LearningCard({ item, image, onClick }: { item: LearningItem; image: string; onClick: () => void }) {
  return (
    <article className="learning-card" onClick={onClick} role="button" tabIndex={0} onKeyDown={(event) => { if (event.key === "Enter") onClick(); }}>
      <div className="learning-card-art" style={{ backgroundImage: `linear-gradient(0deg,rgba(7,18,21,.48),transparent 62%),url("${image}")` }}><span>{item.enrollment_status === "completed" ? <><BadgeCheck size={14} /> COMPLETED</> : <><Play size={12} fill="currentColor" /> YOUR COURSE</>}</span></div>
      <div className="learning-card-content"><span className="section-kicker">{item.category || "LEARNING PATH"} · {item.level}</span><h3>{item.title}</h3><p>{item.subtitle || "Build your skills with practical, expert-led lessons."}</p><div className="learning-card-progress"><div className="progress-caption"><span>{Math.round(Number(item.progress_pct))}% complete</span><span>{item.completed_lessons}/{item.lessons_count} lessons</span></div><div className="progress-track"><span style={{ width: `${item.progress_pct}%` }} /></div></div><button className="learning-card-cta" tabIndex={-1}>{item.enrollment_status === "completed" ? "Revisit course" : "Continue learning"} <ArrowRight size={14} /></button></div>
    </article>
  );
}

function CourseModal({ course, selectedLesson, setSelectedLesson, onClose, onEnroll, onComplete, action, error, onDismissError }: {
  course: CourseDetail;
  selectedLesson: Lesson | null;
  setSelectedLesson: (lesson: Lesson | null) => void;
  onClose: () => void;
  onEnroll: () => void;
  onComplete: () => void;
  action: string;
  error: string;
  onDismissError: () => void;
}) {
  const allLessons = course.modules.flatMap((module) => module.lessons);
  const selectedIndex = selectedLesson ? allLessons.findIndex((lesson) => lesson.id === selectedLesson.id) : -1;
  const videoUrl = selectedLesson?.external_url ? safeVideoUrl(selectedLesson.external_url) : null;

  return (
    <div className="modal-backdrop" onMouseDown={(event) => { if (event.target === event.currentTarget) onClose(); }}>
      <section className="course-modal" role="dialog" aria-modal="true" aria-label={`${course.title} course`}>
        <header className="modal-header"><a className="brand-lockup modal-brand" href="#" onClick={(event) => event.preventDefault()}><span className="brand-mark"><GraduationCap size={18} /></span><span className="brand-word">nithub<span className="brand-dot">.</span></span></a><span className="modal-course-label">YOUR LEARNING SPACE <ChevronRight size={13} /> {course.title}</span><button className="icon-button modal-close" onClick={onClose} aria-label="Close course"><X size={19} /></button></header>
        {error && <div className="modal-alert"><span>{error}</span><button onClick={onDismissError} aria-label="Dismiss"><X size={14} /></button></div>}
        <div className="modal-layout">
          <div className="lesson-view">
            <div className="lesson-player">
              {selectedLesson && videoUrl ? <iframe key={videoUrl} src={videoUrl} title={selectedLesson.title} allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share" allowFullScreen referrerPolicy="strict-origin-when-cross-origin" /> :
                selectedLesson?.content_md ? <div className="lesson-text"><span className="section-kicker">LESSON NOTES</span><h2>{selectedLesson.title}</h2><p>{selectedLesson.content_md}</p></div> :
                <div className="player-placeholder"><div className="player-orb"><Play size={24} fill="currentColor" /></div><span>{selectedLesson ? (selectedLesson.external_url ? "Open this lesson in a new tab" : "Your next lesson awaits") : "Your learning journey starts here"}</span>{selectedLesson?.external_url && <a href={selectedLesson.external_url} target="_blank" rel="noreferrer">Open lesson <ArrowUpRight size={14} /></a>}</div>}
            </div>
            <div className="lesson-info"><div><div className="section-kicker">{selectedLesson ? `${course.title} · LESSON ${selectedIndex + 1}` : "YOUR NEXT CHAPTER"}</div><h2>{selectedLesson?.title || course.title}</h2><p>{selectedLesson ? `${selectedLesson.lesson_type.replaceAll("_", " ")}${selectedLesson.duration_minutes ? ` · ${selectedLesson.duration_minutes} min` : ""}` : course.subtitle || course.short_description}</p></div>
              {selectedLesson && course.is_enrolled && selectedLesson.progress_pct < 100 && <button className="complete-button" onClick={onComplete} disabled={action === "lesson"}>{action === "lesson" ? <span className="button-spinner button-spinner-dark" /> : <><CheckCircle2 size={15} /> Mark complete</>}</button>}
              {selectedLesson && selectedLesson.progress_pct >= 100 && <span className="completed-badge"><CheckCircle2 size={15} /> Completed</span>}
            </div>
            {!course.is_enrolled && <div className="enroll-strip"><div><strong>{formatPrice(course) === "Free" ? "Ready when you are." : "A new skill changes everything."}</strong><span>{formatPrice(course) === "Free" ? "Join this course for free and start learning today." : `${formatPrice(course)} · Talk to a learning advisor to get started.`}</span></div>{formatPrice(course) === "Free" ? <button className="primary-button" onClick={onEnroll} disabled={action === "enroll"}>{action === "enroll" ? <span className="button-spinner" /> : <>Join for free <ArrowRight size={15} /></>}</button> : <a className="primary-button" href="mailto:hello@nithub.in?subject=Course%20enquiry">{busyLabelPrice(formatPrice(course))} <ArrowUpRight size={15} /></a>}</div>}
          </div>
          <aside className="curriculum-panel"><div className="curriculum-top"><div className="section-kicker">THE LEARNING PATH</div><h3>{course.title}</h3><p>{course.category || "Professional learning"} · {course.level}</p>{course.is_enrolled && <div className="curriculum-progress"><div className="progress-caption"><span>Your progress</span><strong>{Math.round(course.progress_pct)}%</strong></div><div className="progress-track"><span style={{ width: `${course.progress_pct}%` }} /></div></div>}</div>
            <div className="curriculum-scroll"><div className="curriculum-summary"><span><BookOpen size={14} /> {course.modules_count} modules</span><span><Clock3 size={14} /> {course.duration_hours ? `${course.duration_hours} hours` : `${course.lessons_count} lessons`}</span></div>
              {course.modules.map((module, index) => <div className="module-item" key={module.id}><div className="module-title"><span>{String(index + 1).padStart(2, "0")}</span><strong>{module.title}</strong><ChevronDown size={14} /></div>{module.description && <p className="module-description">{module.description}</p>}<div className="lesson-list">{module.lessons.map((lesson) => {
                const locked = !course.is_enrolled && !lesson.is_preview;
                return <button key={lesson.id} className={`lesson-row ${selectedLesson?.id === lesson.id ? "lesson-row-active" : ""} ${locked ? "lesson-row-locked" : ""}`} onClick={() => { if (!locked) setSelectedLesson(lesson); }} disabled={locked}>
                  <span className={`lesson-play ${lesson.progress_pct >= 100 ? "lesson-done" : ""}`}>{lesson.progress_pct >= 100 ? <Check size={12} /> : locked ? <LockKeyhole size={12} /> : <Play size={11} fill="currentColor" />}</span>
                  <span className="lesson-row-title">{lesson.title}<small>{lesson.duration_minutes ? `${lesson.duration_minutes} min` : lesson.lesson_type.replaceAll("_", " ")}{lesson.is_preview && !course.is_enrolled ? " · Preview" : ""}</small></span>
                  {locked && <LockKeyhole size={12} className="lesson-lock" />}
                </button>;
              })}</div></div>)}
              {course.learning_outcomes.length > 0 && <div className="outcomes-card"><span className="section-kicker">WHAT YOU’LL LEARN</span>{course.learning_outcomes.map((outcome) => <div key={outcome}><CheckCircle2 size={14} />{outcome}</div>)}</div>}
            </div>
          </aside>
        </div>
      </section>
    </div>
  );
}

function safeVideoUrl(value: string) {
  try {
    const url = new URL(value);
    const host = url.hostname.toLowerCase();
    if (host === "www.youtube-nocookie.com" && url.pathname.startsWith("/embed/")) return url.toString();
    if (["www.youtube.com", "youtube.com", "m.youtube.com"].includes(host) && url.pathname.startsWith("/embed/")) return url.toString();
    if (["player.vimeo.com"].includes(host) && url.pathname.startsWith("/video/")) return url.toString();
    return null;
  } catch {
    return null;
  }
}

function busyLabelPrice(price: string) {
  return price === "Free" ? "Join for free" : "Ask about this course";
}

export default App;
