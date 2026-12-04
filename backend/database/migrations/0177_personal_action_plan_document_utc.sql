-- Historical session-zone offsets can contain seconds that ISO timestamp clients reject.
ALTER FUNCTION app_data.personal_action_plan_document(uuid, timestamptz)
  SET timezone TO 'UTC';

ALTER FUNCTION app_data.personal_action_reminder_document(uuid)
  SET timezone TO 'UTC';
