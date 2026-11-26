-- Run this once in Supabase SQL Editor AFTER nithub_lms_schema.sql.
-- It is additive and does not drop or reset the LMS schema.
-- Then expose the `lms` schema under Project Settings > API > Exposed schemas.

BEGIN;

-- Supabase Auth UUIDs are used as lms.users IDs, preserving the existing FK model.
CREATE OR REPLACE FUNCTION lms.create_lms_user_for_auth()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lms, public, extensions
AS $$
DECLARE
  v_first_name TEXT;
  v_last_name TEXT;
BEGIN
  v_first_name := NULLIF(BTRIM(NEW.raw_user_meta_data ->> 'first_name'), '');
  v_last_name := NULLIF(BTRIM(NEW.raw_user_meta_data ->> 'last_name'), '');

  INSERT INTO lms.users (
    id, account_type, email, first_name, last_name, display_name,
    status, email_verified_at, terms_accepted_at
  )
  VALUES (
    NEW.id,
    'candidate',
    COALESCE(NEW.email, NEW.id::TEXT || '@auth.local'),
    COALESCE(v_first_name, SPLIT_PART(COALESCE(NEW.email, 'learner'), '@', 1)),
    v_last_name,
    NULLIF(BTRIM(CONCAT_WS(' ', v_first_name, v_last_name)), ''),
    'active',
    NEW.email_confirmed_at,
    NULLIF(NEW.raw_user_meta_data ->> 'terms_accepted_at', '')::TIMESTAMPTZ
  )
  ON CONFLICT (id) DO UPDATE
    SET email = EXCLUDED.email,
        first_name = EXCLUDED.first_name,
        last_name = EXCLUDED.last_name,
        display_name = EXCLUDED.display_name,
        email_verified_at = COALESCE(EXCLUDED.email_verified_at, lms.users.email_verified_at),
        updated_at = now();

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created_lms_profile ON auth.users;
CREATE TRIGGER on_auth_user_created_lms_profile
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION lms.create_lms_user_for_auth();

-- Backfill Auth accounts that existed before this integration was installed.
INSERT INTO lms.users (
  id, account_type, email, first_name, last_name, display_name,
  status, email_verified_at
)
SELECT
  au.id,
  'candidate',
  COALESCE(au.email, au.id::TEXT || '@auth.local'),
  COALESCE(NULLIF(BTRIM(au.raw_user_meta_data ->> 'first_name'), ''),
           SPLIT_PART(COALESCE(au.email, 'learner'), '@', 1)),
  NULLIF(BTRIM(au.raw_user_meta_data ->> 'last_name'), ''),
  NULLIF(BTRIM(CONCAT_WS(
    ' ',
    NULLIF(BTRIM(au.raw_user_meta_data ->> 'first_name'), ''),
    NULLIF(BTRIM(au.raw_user_meta_data ->> 'last_name'), '')
  )), ''),
  'active',
  au.email_confirmed_at
FROM auth.users au
ON CONFLICT (id) DO NOTHING;

CREATE OR REPLACE FUNCTION lms.get_course_catalog()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = lms, public
AS $$
  SELECT COALESCE(
    JSONB_AGG(
      JSONB_BUILD_OBJECT(
        'id', c.id,
        'code', c.code,
        'title', c.title,
        'slug', c.slug,
        'subtitle', c.subtitle,
        'short_description', c.short_description,
        'description', c.description,
        'category', cat.name,
        'level', c.level,
        'duration_hours', c.duration_hours,
        'duration_weeks', c.duration_weeks,
        'is_free', c.is_free,
        'list_price', c.list_price,
        'sale_price', c.sale_price,
        'currency', c.currency,
        'rating_avg', c.rating_avg,
        'rating_count', c.rating_count,
        'enrollment_count', c.enrollment_count,
        'is_featured', c.is_featured,
        'modules_count', (
          SELECT COUNT(*) FROM lms.course_modules cm
          WHERE cm.course_id = c.id AND cm.is_published
        ),
        'lessons_count', (
          SELECT COUNT(*) FROM lms.lessons le
          JOIN lms.course_modules cm ON cm.id = le.module_id
          WHERE cm.course_id = c.id AND cm.is_published AND le.is_published
        ),
        'thumbnail', ma.thumbnail_url
      )
      ORDER BY c.is_featured DESC, c.created_at DESC
    ),
    '[]'::JSONB
  )
  FROM lms.courses c
  LEFT JOIN lms.categories cat ON cat.id = c.category_id
  LEFT JOIN lms.media_assets ma ON ma.id = c.thumbnail_asset_id AND ma.deleted_at IS NULL
  WHERE c.status = 'published' AND c.deleted_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION lms.get_course_detail(p_course_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = lms, public
AS $$
  SELECT JSONB_BUILD_OBJECT(
    'id', c.id,
    'code', c.code,
    'title', c.title,
    'slug', c.slug,
    'subtitle', c.subtitle,
    'short_description', c.short_description,
    'description', c.description,
    'category', cat.name,
    'level', c.level,
    'duration_hours', c.duration_hours,
    'duration_weeks', c.duration_weeks,
    'is_free', c.is_free,
    'list_price', c.list_price,
    'sale_price', c.sale_price,
    'currency', c.currency,
    'rating_avg', c.rating_avg,
    'rating_count', c.rating_count,
    'enrollment_count', c.enrollment_count,
    'is_featured', c.is_featured,
    'modules_count', (
      SELECT COUNT(*) FROM lms.course_modules cm
      WHERE cm.course_id = c.id AND cm.is_published
    ),
    'lessons_count', (
      SELECT COUNT(*) FROM lms.lessons le
      JOIN lms.course_modules cm ON cm.id = le.module_id
      WHERE cm.course_id = c.id AND cm.is_published AND le.is_published
    ),
    'thumbnail', ma.thumbnail_url,
    'learning_outcomes', c.learning_outcomes,
    'requirements', c.requirements,
    'is_enrolled', COALESCE((
      SELECT TRUE FROM lms.enrollments e
      WHERE e.user_id = auth.uid() AND e.course_id = c.id
        AND e.status IN ('active', 'completed')
      LIMIT 1
    ), FALSE),
    'enrollment_status', (
      SELECT e.status::TEXT FROM lms.enrollments e
      WHERE e.user_id = auth.uid() AND e.course_id = c.id
        AND e.status IN ('active', 'completed', 'on_hold')
      ORDER BY e.created_at DESC LIMIT 1
    ),
    'progress_pct', COALESCE((
      SELECT e.progress_pct FROM lms.enrollments e
      WHERE e.user_id = auth.uid() AND e.course_id = c.id
        AND e.status IN ('active', 'completed', 'on_hold')
      ORDER BY e.created_at DESC LIMIT 1
    ), 0),
    'modules', COALESCE((
      SELECT JSONB_AGG(
        JSONB_BUILD_OBJECT(
          'id', cm.id,
          'title', cm.title,
          'description', cm.description,
          'lessons', COALESCE((
            SELECT JSONB_AGG(
              JSONB_BUILD_OBJECT(
                'id', le.id,
                'title', le.title,
                'lesson_type', le.lesson_type,
                'content_md', CASE
                  WHEN COALESCE((
                    SELECT TRUE FROM lms.enrollments e
                    WHERE e.user_id = auth.uid() AND e.course_id = c.id
                      AND e.status IN ('active', 'completed')
                    LIMIT 1
                  ), FALSE) OR le.is_preview THEN le.content_md
                  ELSE NULL
                END,
                'external_url', CASE
                  WHEN COALESCE((
                    SELECT TRUE FROM lms.enrollments e
                    WHERE e.user_id = auth.uid() AND e.course_id = c.id
                      AND e.status IN ('active', 'completed')
                    LIMIT 1
                  ), FALSE) OR le.is_preview THEN le.external_url
                  ELSE NULL
                END,
                'duration_minutes', le.duration_minutes,
                'is_preview', le.is_preview,
                'is_mandatory', le.is_mandatory,
                'progress_pct', COALESCE(lp.progress_pct, 0),
                'status', COALESCE(lp.status::TEXT, 'not_started')
              )
              ORDER BY le.sort_order
            )
            FROM lms.lessons le
            LEFT JOIN lms.lesson_progress lp ON lp.lesson_id = le.id
              AND lp.enrollment_id = (
                SELECT e.id FROM lms.enrollments e
                WHERE e.user_id = auth.uid() AND e.course_id = c.id
                  AND e.status IN ('active', 'completed', 'on_hold')
                ORDER BY e.created_at DESC LIMIT 1
              )
            WHERE le.module_id = cm.id AND le.is_published
          ), '[]'::JSONB)
        )
        ORDER BY cm.sort_order
      )
      FROM lms.course_modules cm
      WHERE cm.course_id = c.id AND cm.is_published
    ), '[]'::JSONB)
  )
  FROM lms.courses c
  LEFT JOIN lms.categories cat ON cat.id = c.category_id
  LEFT JOIN lms.media_assets ma ON ma.id = c.thumbnail_asset_id AND ma.deleted_at IS NULL
  WHERE c.id = p_course_id AND c.status = 'published' AND c.deleted_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION lms.get_my_learning()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = lms, public
AS $$
  SELECT COALESCE(
    JSONB_AGG(
      JSONB_BUILD_OBJECT(
        'enrollment_id', e.id,
        'course_id', c.id,
        'title', c.title,
        'subtitle', c.subtitle,
        'category', cat.name,
        'level', c.level,
        'progress_pct', e.progress_pct,
        'enrollment_status', e.status,
        'lessons_count', (
          SELECT COUNT(*) FROM lms.lessons le
          JOIN lms.course_modules cm ON cm.id = le.module_id
          WHERE cm.course_id = c.id AND cm.is_published AND le.is_published
        ),
        'completed_lessons', (
          SELECT COUNT(*) FROM lms.lesson_progress lp
          JOIN lms.lessons le ON le.id = lp.lesson_id
          JOIN lms.course_modules cm ON cm.id = le.module_id
          WHERE lp.enrollment_id = e.id AND lp.status = 'completed'
            AND cm.is_published AND le.is_published
        ),
        'duration_hours', c.duration_hours,
        'thumbnail', ma.thumbnail_url
      )
      ORDER BY e.last_accessed_at DESC NULLS LAST, e.created_at DESC
    ),
    '[]'::JSONB
  )
  FROM lms.enrollments e
  JOIN lms.courses c ON c.id = e.course_id
  LEFT JOIN lms.categories cat ON cat.id = c.category_id
  LEFT JOIN lms.media_assets ma ON ma.id = c.thumbnail_asset_id AND ma.deleted_at IS NULL
  WHERE e.user_id = auth.uid()
    AND e.status IN ('active', 'completed', 'on_hold')
    AND c.deleted_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION lms.enroll_in_free_course(p_course_id UUID)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lms, public
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_enrollment_id UUID;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Sign in to enroll in a course.' USING ERRCODE = '28000';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM lms.courses c
    WHERE c.id = p_course_id AND c.status = 'published' AND c.deleted_at IS NULL
      AND (c.is_free OR COALESCE(c.sale_price, c.list_price, 0) = 0)
  ) THEN
    RAISE EXCEPTION 'This course is not available for free enrollment.' USING ERRCODE = '22023';
  END IF;

  INSERT INTO lms.enrollments (
    enrollment_number, user_id, course_id, source, status, access_starts_at
  )
  VALUES (
    'NIT-' || UPPER(SUBSTRING(REPLACE(gen_random_uuid()::TEXT, '-', ''), 1, 12)),
    v_user_id, p_course_id, 'free', 'active', now()
  )
  ON CONFLICT (user_id, course_id)
    WHERE status IN ('pending_payment', 'active', 'on_hold')
  DO NOTHING
  RETURNING id INTO v_enrollment_id;

  IF v_enrollment_id IS NULL THEN
    SELECT e.id INTO v_enrollment_id
    FROM lms.enrollments e
    WHERE e.user_id = v_user_id AND e.course_id = p_course_id
      AND e.status IN ('active', 'completed', 'on_hold')
    ORDER BY e.created_at DESC LIMIT 1;
  END IF;

  UPDATE lms.courses
  SET enrollment_count = (
    SELECT COUNT(*) FROM lms.enrollments e
    WHERE e.course_id = p_course_id
      AND e.status IN ('active', 'completed', 'on_hold')
  )
  WHERE id = p_course_id;

  RETURN v_enrollment_id;
END;
$$;

CREATE OR REPLACE FUNCTION lms.update_lesson_progress(
  p_course_id UUID,
  p_lesson_id UUID,
  p_progress_pct NUMERIC,
  p_last_position_seconds INT
)
RETURNS NUMERIC
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = lms, public
AS $$
DECLARE
  v_user_id UUID := auth.uid();
  v_enrollment_id UUID;
  v_course_progress NUMERIC(5,2);
  v_total_lessons INT;
  v_completed_lessons INT;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Sign in to save lesson progress.' USING ERRCODE = '28000';
  END IF;

  IF p_progress_pct IS NULL OR p_progress_pct < 0 OR p_progress_pct > 100
     OR p_last_position_seconds IS NULL OR p_last_position_seconds < 0 THEN
    RAISE EXCEPTION 'Lesson progress values are invalid.' USING ERRCODE = '22023';
  END IF;

  SELECT e.id INTO v_enrollment_id
  FROM lms.enrollments e
  WHERE e.user_id = v_user_id AND e.course_id = p_course_id
    AND e.status = 'active'
  ORDER BY e.created_at DESC LIMIT 1;

  IF v_enrollment_id IS NULL THEN
    RAISE EXCEPTION 'An active course enrollment is required.' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM lms.lessons le
    JOIN lms.course_modules cm ON cm.id = le.module_id
    WHERE le.id = p_lesson_id AND cm.course_id = p_course_id
      AND le.is_published AND cm.is_published
  ) THEN
    RAISE EXCEPTION 'This lesson is not available in the enrolled course.' USING ERRCODE = '22023';
  END IF;

  INSERT INTO lms.lesson_progress (
    enrollment_id, lesson_id, status, progress_pct,
    last_position_seconds, first_viewed_at, completed_at, updated_at
  )
  VALUES (
    v_enrollment_id, p_lesson_id,
    CASE WHEN p_progress_pct >= 100 THEN 'completed'::lms.progress_status
         ELSE 'in_progress'::lms.progress_status END,
    p_progress_pct, p_last_position_seconds, now(),
    CASE WHEN p_progress_pct >= 100 THEN now() ELSE NULL END, now()
  )
  ON CONFLICT (enrollment_id, lesson_id) DO UPDATE
    SET status = CASE
          WHEN EXCLUDED.progress_pct >= 100 THEN 'completed'::lms.progress_status
          WHEN lms.lesson_progress.status = 'completed' THEN 'completed'::lms.progress_status
          ELSE 'in_progress'::lms.progress_status
        END,
        progress_pct = GREATEST(lms.lesson_progress.progress_pct, EXCLUDED.progress_pct),
        last_position_seconds = EXCLUDED.last_position_seconds,
        first_viewed_at = COALESCE(lms.lesson_progress.first_viewed_at, EXCLUDED.first_viewed_at),
        completed_at = COALESCE(lms.lesson_progress.completed_at, EXCLUDED.completed_at),
        updated_at = now();

  SELECT COUNT(*) INTO v_total_lessons
  FROM lms.lessons le
  JOIN lms.course_modules cm ON cm.id = le.module_id
  WHERE cm.course_id = p_course_id AND cm.is_published
    AND le.is_published AND le.is_mandatory;

  SELECT COUNT(*) INTO v_completed_lessons
  FROM lms.lesson_progress lp
  JOIN lms.lessons le ON le.id = lp.lesson_id
  JOIN lms.course_modules cm ON cm.id = le.module_id
  WHERE lp.enrollment_id = v_enrollment_id AND lp.status = 'completed'
    AND cm.is_published AND le.is_published AND le.is_mandatory;

  v_course_progress := CASE
    WHEN v_total_lessons = 0 THEN 0
    ELSE ROUND(v_completed_lessons::NUMERIC * 100 / v_total_lessons, 2)
  END;

  UPDATE lms.enrollments
  SET progress_pct = v_course_progress,
      last_accessed_at = now(),
      status = CASE WHEN v_course_progress >= 100 THEN 'completed'::lms.enrollment_status
                    ELSE 'active'::lms.enrollment_status END,
      completed_at = CASE WHEN v_course_progress >= 100 THEN COALESCE(completed_at, now())
                          ELSE NULL END
  WHERE id = v_enrollment_id;

  RETURN v_course_progress;
END;
$$;

GRANT USAGE ON SCHEMA lms TO anon, authenticated;
REVOKE ALL ON ALL TABLES IN SCHEMA lms FROM PUBLIC, anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA lms FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION lms.create_lms_user_for_auth() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION lms.get_course_catalog() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION lms.get_course_detail(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION lms.get_my_learning() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION lms.enroll_in_free_course(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION lms.update_lesson_progress(UUID, UUID, NUMERIC, INT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION lms.get_course_catalog() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION lms.get_course_detail(UUID) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION lms.get_my_learning() TO authenticated;
GRANT EXECUTE ON FUNCTION lms.enroll_in_free_course(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION lms.update_lesson_progress(UUID, UUID, NUMERIC, INT) TO authenticated;

-- Minimal sample catalogue for a first launch. Re-running this block is safe.
INSERT INTO lms.categories (name, slug, description, sort_order)
VALUES
  ('Artificial Intelligence', 'artificial-intelligence', 'Practical AI and machine learning skills.', 1),
  ('Software Development', 'software-development', 'Build real-world software with confidence.', 2),
  ('Career Essentials', 'career-essentials', 'Tools and habits for a career that keeps growing.', 3)
ON CONFLICT (slug) DO NOTHING;

INSERT INTO lms.courses (
  code, title, slug, subtitle, short_description, description, category_id,
  level, delivery_mode, duration_hours, duration_weeks, access_validity_days,
  learning_outcomes, requirements, currency, list_price, is_free, has_certificate,
  status, is_featured, published_at
)
VALUES
  (
    'NIT-AI-101', 'AI, Made Practical', 'ai-made-practical',
    'Your friendly, hands-on introduction to artificial intelligence.',
    'Understand generative AI and put it to work through practical projects.',
    'A clear, hands-on introduction to generative AI, thoughtful prompt design, and the building blocks behind modern AI tools.',
    (SELECT id FROM lms.categories WHERE slug = 'artificial-intelligence'),
    'beginner', 'self_paced', 4, 2, NULL,
    '["Explain how modern AI works","Write clear, useful prompts","Build a small AI-powered project"]'::JSONB,
    '["No coding experience required"]'::JSONB,
    'INR', 0, TRUE, TRUE, 'published', TRUE, now()
  ),
  (
    'NIT-PY-101', 'Python for the Curious', 'python-for-the-curious',
    'Go from your very first line to a working mini project.',
    'Learn Python fundamentals by building, experimenting, and solving problems.',
    'Get comfortable with Python through short explanations, practical examples, and a final project you can share.',
    (SELECT id FROM lms.categories WHERE slug = 'software-development'),
    'beginner', 'self_paced', 6, 3, NULL,
    '["Use Python variables and data types","Write reusable functions","Build a small command-line project"]'::JSONB,
    '["A computer and a curious mind"]'::JSONB,
    'INR', 0, TRUE, TRUE, 'published', TRUE, now()
  ),
  (
    'NIT-PM-101', 'Think Like a Product Builder', 'think-like-a-product-builder',
    'Turn a good idea into something people actually need.',
    'Learn the fundamentals of product thinking, discovery, and prototyping.',
    'Practice the core habits of product discovery and turn a real user problem into a tested, clearly communicated solution.',
    (SELECT id FROM lms.categories WHERE slug = 'career-essentials'),
    'all_levels', 'self_paced', 3, 2, NULL,
    '["Frame meaningful user problems","Prioritize product opportunities","Present a clear product concept"]'::JSONB,
    '["No prior product experience required"]'::JSONB,
    'INR', 0, TRUE, TRUE, 'published', FALSE, now()
  )
ON CONFLICT (slug) DO NOTHING;

DO $$
DECLARE
  c RECORD;
  m1 UUID;
  m2 UUID;
BEGIN
  FOR c IN
    SELECT id, slug FROM lms.courses
    WHERE slug IN ('ai-made-practical', 'python-for-the-curious', 'think-like-a-product-builder')
  LOOP
    IF NOT EXISTS (SELECT 1 FROM lms.course_modules WHERE course_id = c.id) THEN
      IF c.slug = 'ai-made-practical' THEN
        INSERT INTO lms.course_modules (course_id, title, description, sort_order)
        VALUES (c.id, 'Meet your AI co-pilot', 'Build a mental model of modern AI and explore what it can do.', 1)
        RETURNING id INTO m1;
        INSERT INTO lms.course_modules (course_id, title, description, sort_order)
        VALUES (c.id, 'From prompts to projects', 'Practice clear prompts and bring a small idea to life.', 2)
        RETURNING id INTO m2;
      ELSIF c.slug = 'python-for-the-curious' THEN
        INSERT INTO lms.course_modules (course_id, title, description, sort_order)
        VALUES (c.id, 'Your first Python steps', 'Learn the language by writing and running your first code.', 1)
        RETURNING id INTO m1;
        INSERT INTO lms.course_modules (course_id, title, description, sort_order)
        VALUES (c.id, 'Code that does something', 'Use conditions and functions to build something useful.', 2)
        RETURNING id INTO m2;
      ELSE
        INSERT INTO lms.course_modules (course_id, title, description, sort_order)
        VALUES (c.id, 'Start with people', 'Find the real problem behind a promising idea.', 1)
        RETURNING id INTO m1;
        INSERT INTO lms.course_modules (course_id, title, description, sort_order)
        VALUES (c.id, 'Make the idea tangible', 'Shape, test, and explain your first product concept.', 2)
        RETURNING id INTO m2;
      END IF;

      INSERT INTO lms.lessons (
        module_id, title, lesson_type, content_md, external_url,
        duration_minutes, is_preview, sort_order
      ) VALUES
        (m1, 'Welcome to your learning path', 'text',
         'Get comfortable, set an intention, and take your first small step. This course is designed to help you learn by trying things out—not by memorizing a wall of jargon.',
         NULL, 4, TRUE, 1),
        (m1, 'The big idea, simply explained', 'video', NULL,
         'https://www.youtube-nocookie.com/embed/aircAruvnKk', 9, TRUE, 2),
        (m2, 'Make your first project', 'text',
         'Take one idea from the course and make a tiny first version. Write down what you tried, what surprised you, and one thing you would improve next.',
         NULL, 12, FALSE, 1),
        (m2, 'A next step worth taking', 'text',
         'You have made it through the learning path. Pick one real-world opportunity to practice your new skills this week, and keep building from there.',
         NULL, 6, FALSE, 2);
    END IF;
  END LOOP;
END;
$$;

COMMIT;
