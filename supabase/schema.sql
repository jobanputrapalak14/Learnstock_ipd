-- LearnStocks Supabase Schema
-- Paste and run this entire script in Supabase Dashboard -> SQL Editor -> New Query

-- 1. Profiles table (linked to auth.users)
CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  name text,
  email text,
  age integer,
  experience text,
  risk_tolerance text DEFAULT 'Medium',
  investment_goals text[] DEFAULT '{}',
  points numeric NOT NULL DEFAULT 10000,
  profile_completed boolean NOT NULL DEFAULT false,
  last_login_date timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Automatically create a profile row when a new user signs up
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, name, email)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data->>'full_name', NEW.raw_user_meta_data->>'name', ''),
    NEW.email
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- 2. Sectors lookup table
CREATE TABLE IF NOT EXISTS public.sectors (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text UNIQUE NOT NULL,
  description text,
  created_at timestamptz DEFAULT now()
);

INSERT INTO public.sectors (name) VALUES
  ('IT'),
  ('Banking & Finance'),
  ('Healthcare & Pharma'),
  ('Energy'),
  ('FMCG'),
  ('Automobile'),
  ('Infrastructure'),
  ('Telecom'),
  ('Metals & Mining'),
  ('Real Estate')
ON CONFLICT (name) DO NOTHING;

-- 3. User preferred sectors
CREATE TABLE IF NOT EXISTS public.user_sectors (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  sector text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 4. Portfolio holdings
CREATE TABLE IF NOT EXISTS public.holdings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  stock_symbol text NOT NULL,
  quantity integer NOT NULL DEFAULT 0,
  average_buy_price numeric NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- 5. Transactions & reward log
CREATE TABLE IF NOT EXISTS public.transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  stock_symbol text NOT NULL,
  quantity numeric NOT NULL DEFAULT 1,
  price numeric NOT NULL DEFAULT 0,
  type text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 6. Gamification activity log
CREATE TABLE IF NOT EXISTS public.user_game_activity (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  game_type text NOT NULL,
  game_id text NOT NULL,
  difficulty_level text NOT NULL DEFAULT 'medium',
  score numeric NOT NULL DEFAULT 0,
  outcome text NOT NULL,
  metadata jsonb DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 7. Knowledge progression snapshots
CREATE TABLE IF NOT EXISTS public.user_knowledge_progress (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  knowledge_score numeric NOT NULL DEFAULT 50,
  calculated_from text NOT NULL,
  snapshot_date date NOT NULL DEFAULT CURRENT_DATE,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 8. Daily cumulative points view (used by Games.tsx)
CREATE OR REPLACE VIEW public.user_daily_progress_view AS
SELECT
  user_id,
  to_char(created_at::date, 'YYYY-MM-DD') AS day,
  SUM(SUM(price)) OVER (
    PARTITION BY user_id
    ORDER BY created_at::date
  ) AS score
FROM public.transactions
WHERE type = 'REWARD'
GROUP BY user_id, created_at::date;

-- 9. RPC to increment user points safely
CREATE OR REPLACE FUNCTION public.increment_points(amount numeric)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  new_points numeric;
BEGIN
  UPDATE public.profiles
  SET points = COALESCE(points, 0) + amount,
      updated_at = now()
  WHERE id = auth.uid()
  RETURNING points INTO new_points;

  RETURN COALESCE(new_points, 0);
END;
$$;

-- 10. Row-Level Security (RLS)
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sectors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_sectors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.holdings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_game_activity ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_knowledge_progress ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own profile" ON public.profiles
  FOR SELECT USING (auth.uid() = id);
CREATE POLICY "Users can update own profile" ON public.profiles
  FOR UPDATE USING (auth.uid() = id);
CREATE POLICY "Users can insert own profile" ON public.profiles
  FOR INSERT WITH CHECK (auth.uid() = id);

CREATE POLICY "Anyone can view sectors" ON public.sectors
  FOR SELECT USING (true);

CREATE POLICY "Users manage own sectors" ON public.user_sectors
  FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users manage own holdings" ON public.holdings
  FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users manage own transactions" ON public.transactions
  FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users manage own game activity" ON public.user_game_activity
  FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users manage own knowledge progress" ON public.user_knowledge_progress
  FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
