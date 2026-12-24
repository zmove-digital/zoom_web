-- Execute no SQL Editor do Supabase para suportar assinatura mensal (R$ 9,90)

ALTER TABLE profiles
ADD COLUMN IF NOT EXISTS subscription_expires_at timestamptz;

-- Opcional: se já existirem assinaturas antigas marcadas como active sem expiração,
-- define 30 dias a partir de updated_at
UPDATE profiles
SET subscription_expires_at = COALESCE(updated_at, now()) + interval '30 days'
WHERE subscription_status = 'active' AND subscription_expires_at IS NULL;

SELECT column_name, data_type
FROM information_schema.columns
WHERE table_name = 'profiles'
ORDER BY ordinal_position;