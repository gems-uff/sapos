# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class WidenNotificationLogToAndSubject < ActiveRecord::Migration[7.0]
  def up
    change_column :notification_logs, :to, :text
    change_column :notification_logs, :subject, :text
  end

  def down
    change_column :notification_logs, :to, :string, limit: 255
    change_column :notification_logs, :subject, :string, limit: 255
  end
end
