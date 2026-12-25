/** The quiz API (API Gateway, called straight from the browser so the authorizer sees the real client IP). */
const QUIZ_API = 'https://elfoxu5sxf.execute-api.eu-north-1.amazonaws.com/prod';
export const JOIN_URL = `${QUIZ_API}/join`;
export const LEAVE_URL = `${QUIZ_API}/leave`;
