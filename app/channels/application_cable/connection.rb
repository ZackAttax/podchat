module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user_id

    def connect
      user = env["warden"]&.user(:user)
      reject_unauthorized_connection unless user

      self.current_user_id = user.id
    end
  end
end
