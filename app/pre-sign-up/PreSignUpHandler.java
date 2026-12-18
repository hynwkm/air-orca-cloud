package com.airorca;

import java.util.Map;

public class PreSignUpHandler {

    @SuppressWarnings("unchecked")
    public Map<String, Object> handleRequest(
            Map<String, Object> event) {

        if ("PreSignUp_SignUp".equals(event.get("triggerSource"))) {

            Map<String, Object> response
                    = (Map<String, Object>) event.get("response");

            response.put("autoConfirmUser", true);
            response.put("autoVerifyEmail", true);
        }

        return event;
    }
}
