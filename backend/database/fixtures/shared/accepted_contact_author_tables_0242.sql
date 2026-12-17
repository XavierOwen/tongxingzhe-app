\ir author_transition_0232.sql
ALTER TABLE app_data.contacts ADD UNIQUE (contact_id,workspace_id,project_id,deleted_author_key);
ALTER TABLE app_data.change_feed
  ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1),
  ADD UNIQUE (cursor_token,workspace_id,aggregate_id,deleted_author_key),
  ADD CONSTRAINT feed_0242 FOREIGN KEY (aggregate_id,workspace_id,project_id,deleted_author_key)
    REFERENCES app_data.contacts(contact_id,workspace_id,project_id,deleted_author_key) DEFERRABLE;
ALTER TABLE app_data.processed_commands
  DROP CONSTRAINT processed_commands_pkey,
  ADD COLUMN receipt_id_0242 uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD COLUMN organization_id uuid,
  ADD COLUMN deleted_author_key uuid,
  ADD CONSTRAINT receipt_actor_0242 CHECK (
    num_nonnulls(app_user_id,deleted_author_key)=1 AND (organization_id IS NULL)=(app_user_id IS NOT NULL)
    AND (app_user_id IS NOT NULL OR result_code='accepted')),
  ADD UNIQUE (app_user_id,command_id),
  ADD UNIQUE (organization_id,deleted_author_key,command_id),
  ADD CONSTRAINT receipt_feed_0242 FOREIGN KEY (server_cursor,organization_id,aggregate_id,deleted_author_key)
    REFERENCES app_data.change_feed(cursor_token,workspace_id,aggregate_id,deleted_author_key) DEFERRABLE;
ALTER TABLE app_data.contact_audit_events
  ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1);
ALTER TABLE app_data.contact_revisions
  ADD COLUMN deleted_editor_key uuid,
  ALTER COLUMN revised_by_app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(revised_by_app_user_id,deleted_editor_key)=1);
